import AppKit
import Darwin
import UniformTypeIdentifiers

/// One row of the "top apps" list: an app with all of its helper processes summed up,
/// or a standalone process (e.g. `node`) that doesn't belong to any app.
struct AppUsage {
    let id: String
    let name: String
    let icon: NSImage
    /// Share of the whole machine (all cores), 0...1, comparable to the CPU number in the menu bar.
    /// nil until two samples exist.
    let cpu: Double?
    /// Memory footprint in bytes (same metric as Activity Monitor's "Memory" column).
    let memory: UInt64
    /// The running app, when the row is an app (used for "Quit").
    let app: NSRunningApplication?
}

/// Lists the current user's processes with libproc and groups them by the app responsible for them.
/// Only runs while the panel is open, so it costs nothing the rest of the time.
///
/// Processes owned by other users (root daemons, `_windowserver`, ...) are not readable without
/// elevated privileges, so they are left out.
@MainActor
final class ProcessMonitor {
    private struct CPUSample { let time: UInt64 } // nanoseconds of user + system CPU

    private var lastCPU: [pid_t: CPUSample] = [:]
    private var lastWall: UInt64 = 0
    private var iconCache: [String: NSImage] = [:]
    /// Owner app pid for each process (0 = none). A process's owner doesn't change, so it's resolved once.
    private var ownerCache: [pid_t: pid_t] = [:]
    private let timebase: (numer: UInt64, denom: UInt64)
    private let cores = Double(ProcessInfo.processInfo.activeProcessorCount)
    private let selfPID = getpid()

    /// Private libquarantine/libsystem API used by Activity Monitor to attribute XPC helpers
    /// (e.g. WebKit content processes) to the app that launched them. Looked up at runtime;
    /// if it ever disappears we fall back to the parent-process chain.
    private typealias ResponsibleFn = @convention(c) (pid_t) -> pid_t
    private let responsible: ResponsibleFn? = {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(sym, to: ResponsibleFn.self)
    }()

    init() {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        timebase = (UInt64(info.numer), UInt64(max(info.denom, 1)))
    }

    /// Drops all per-process state (called when the panel closes).
    func reset() {
        lastCPU.removeAll()
        lastWall = 0
        iconCache.removeAll()
        ownerCache.removeAll()
    }

    func sample() -> [AppUsage] {
        let now = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)
        let wall = lastWall == 0 ? 0 : now - lastWall
        lastWall = now

        // Running apps by pid, for grouping, names and icons.
        var apps: [pid_t: NSRunningApplication] = [:]
        for app in NSWorkspace.shared.runningApplications where app.processIdentifier > 0 {
            apps[app.processIdentifier] = app
        }

        struct Group { var name: String; var icon: NSImage; var cpu: UInt64 = 0; var cpuKnown = false; var memory: UInt64 = 0; var app: NSRunningApplication? }
        var groups: [String: Group] = [:]
        var seen: [pid_t: CPUSample] = [:]

        for pid in allPIDs() where pid > 0 {
            guard let usage = rusage(pid) else { continue } // not ours to read
            let cpuTime = toNanos(usage.ri_user_time + usage.ri_system_time)
            seen[pid] = CPUSample(time: cpuTime)

            let ownerPID: pid_t
            if let cached = ownerCache[pid] {
                ownerPID = cached
            } else {
                ownerPID = owningApp(of: pid, apps: apps)?.processIdentifier ?? 0
                ownerCache[pid] = ownerPID
            }
            let owner = ownerPID > 0 ? apps[ownerPID] : nil
            let key: String
            if let owner {
                key = "app:\(owner.processIdentifier)"
                if groups[key] == nil {
                    groups[key] = Group(name: cleanName(owner.localizedName ?? "App"), icon: icon(for: owner), app: owner)
                }
            } else {
                let name = processName(pid)
                key = "proc:\(name)"
                if groups[key] == nil {
                    groups[key] = Group(name: name, icon: genericIcon())
                }
            }

            groups[key]!.memory += usage.ri_phys_footprint
            if wall > 0, let prev = lastCPU[pid], cpuTime >= prev.time {
                groups[key]!.cpu += cpuTime - prev.time
                groups[key]!.cpuKnown = true
            }
        }
        lastCPU = seen // also forgets processes that exited
        ownerCache = ownerCache.filter { seen[$0.key] != nil }

        let denominator = Double(wall) * cores
        return groups.map { key, g in
            AppUsage(id: key, name: g.name, icon: g.icon,
                     cpu: (wall > 0 && denominator > 0) ? min(1, Double(g.cpu) / denominator) : nil,
                     memory: g.memory, app: g.app)
        }
    }

    // MARK: - libproc

    private func allPIDs() -> [pid_t] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) + 64) // room for processes started meanwhile
        let filled = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return filled > 0 ? Array(pids.prefix(Int(filled))) : []
    }

    private func rusage(_ pid: pid_t) -> rusage_info_v2? {
        var info = rusage_info_v2()
        let ok = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
            }
        }
        return ok == 0 ? info : nil
    }

    private func parent(of pid: pid_t) -> pid_t? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return pid_t(info.pbi_ppid)
    }

    private func processName(_ pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: Int(MAXCOMLEN) * 2 + 1)
        proc_name(pid, &buffer, UInt32(buffer.count))
        let name = String(cString: buffer)
        return name.isEmpty ? "pid \(pid)" : name
    }

    /// The app a process belongs to: the responsible app if the system knows it,
    /// otherwise the nearest ancestor that is an app.
    ///
    /// Helpers that register as apps themselves (Safari's "Web Content", Docker's VM service) are
    /// background-only, so a regular app the user can see wins over them.
    private func owningApp(of pid: pid_t, apps: [pid_t: NSRunningApplication]) -> NSRunningApplication? {
        let own = apps[pid]
        if let own, own.activationPolicy == .regular { return own }
        if let responsible, case let r = responsible(pid), r > 0, r != pid, let app = apps[r] { return app }
        var current = pid
        for _ in 0..<8 {
            guard let ppid = parent(of: current), ppid > 1 else { break }
            if let app = apps[ppid], app.activationPolicy == .regular { return app }
            current = ppid
        }
        return own
    }

    /// Some apps put invisible direction marks in their names (e.g. "\u{200E}WhatsApp").
    private func cleanName(_ name: String) -> String {
        String(String.UnicodeScalarView(name.unicodeScalars.filter { $0.properties.generalCategory != .format }))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func toNanos(_ machTime: UInt64) -> UInt64 {
        machTime / timebase.denom * timebase.numer + (machTime % timebase.denom) * timebase.numer / timebase.denom
    }

    // MARK: - Icons

    private func icon(for app: NSRunningApplication) -> NSImage {
        let key = app.bundleIdentifier ?? "pid:\(app.processIdentifier)"
        if let cached = iconCache[key] { return cached }
        let image = (app.icon?.copy() as? NSImage) ?? genericIcon()
        image.size = NSSize(width: 18, height: 18)
        iconCache[key] = image
        return image
    }

    private func genericIcon() -> NSImage {
        if let cached = iconCache["generic"] { return cached }
        let image = NSWorkspace.shared.icon(for: .unixExecutable)
        image.size = NSSize(width: 18, height: 18)
        iconCache["generic"] = image
        return image
    }

    /// Only regular apps (the ones with a Dock icon) can be quit from the panel. Background services
    /// such as virtualization or sync agents are left alone: quitting them can break the app that uses them.
    func canQuit(_ app: NSRunningApplication) -> Bool {
        app.activationPolicy == .regular && app.processIdentifier != selfPID && app.bundleIdentifier != "com.apple.finder"
    }
}
