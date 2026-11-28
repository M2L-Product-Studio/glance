import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    /// Seconds between samples. This is the main knob for resource usage.
    private let interval: TimeInterval = 2

    private let stats = SystemStats()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var timer: Timer?
    private var lastTitle = ""
    private var menuIsOpen = false
    private var lastCPU: CPUUsage?
    private var shownCPU: Int?
    private var shownCPUAt = Date.distantPast
    private var shownRAM: Int?

    private let titleFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    private lazy var titleWidth: CGFloat = ceil(("CPU 100%  RAM 100%" as NSString).size(withAttributes: [.font: titleFont]).width)

    private enum Row: Int { case cpu, cpuSplit, memory, app, wired, compressed, pressure, swap }
    private let statsView = StatsView(rows: [
        .init(label: "CPU", secondary: false),
        .init(label: "User / System", secondary: true, separatorAfter: true),
        .init(label: "Memory", secondary: false),
        .init(label: "App", secondary: true),
        .init(label: "Wired", secondary: true),
        .init(label: "Compressed", secondary: true),
        .init(label: "Pressure", secondary: true),
        .init(label: "Swap", secondary: true),
    ])
    private let loginItem = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Fixed width sized for the widest value, so the menu bar never shifts as numbers change.
        statusItem.length = titleWidth + 8
        statusItem.button?.imagePosition = .imageOnly
        statusItem.menu = buildMenu()

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(pause), name: NSWorkspace.screensDidSleepNotification, object: nil)
        ws.addObserver(self, selector: #selector(pause), name: NSWorkspace.willSleepNotification, object: nil)
        ws.addObserver(self, selector: #selector(pause), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        ws.addObserver(self, selector: #selector(resume), name: NSWorkspace.screensDidWakeNotification, object: nil)
        ws.addObserver(self, selector: #selector(resume), name: NSWorkspace.didWakeNotification, object: nil)
        ws.addObserver(self, selector: #selector(resume), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)

        resume()
    }

    // MARK: - Sampling

    @objc private func resume() {
        guard timer == nil else { return }
        _ = stats.cpu() // reset the CPU delta so the first value after a pause is accurate
        let t = Timer(timeInterval: interval, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        t.tolerance = interval / 4 // lets macOS coalesce wakeups
        RunLoop.main.add(t, forMode: .common) // keep ticking while the menu is open
        timer = t
        tick()
    }

    @objc private func pause() {
        timer?.invalidate()
        timer = nil
    }

    @objc private func tick() {
        let cpu = stats.cpu()
        let mem = stats.memory()
        if let cpu { lastCPU = cpu }

        // Every menu bar change costs a re-render per display (done in software by AppKit, ~20 ms each),
        // so the bar only changes on meaningful moves. CPU idles with ±1–2 point noise; skip that.
        let now = Date()
        if let c = lastCPU {
            let v = percent(c.total)
            if shownCPU == nil || abs(v - shownCPU!) >= 3 || (v != shownCPU && now.timeIntervalSince(shownCPUAt) >= 10) {
                shownCPU = v
                shownCPUAt = now
            }
        }
        if let m = mem { shownRAM = percent(m.fraction) }

        let title = "CPU \(shownCPU.map { "\($0)%" } ?? "–")  RAM \(shownRAM.map { "\($0)%" } ?? "–")"
        if title != lastTitle {
            statusItem.button?.image = titleImage(title)
            lastTitle = title
        }

        if menuIsOpen { updateMenu(mem: mem) }
    }

    /// Pre-renders the title into a template bitmap. Handing the menu bar a ready-made image is
    /// much cheaper than letting NSStatusBarButton lay out text on every update.
    private func titleImage(_ title: String) -> NSImage {
        let attrs: [NSAttributedString.Key: Any] = [.font: titleFont, .foregroundColor: NSColor.black]
        let text = title as NSString
        let textSize = text.size(withAttributes: attrs)
        // Constant image size: the button's intrinsic size never changes, so no relayout per update.
        let size = NSSize(width: titleWidth, height: NSStatusBar.system.thickness)
        let origin = NSPoint(x: (size.width - textSize.width) / 2, y: (size.height - textSize.height) / 2)

        // One bitmap per screen scale in use (e.g. 1x external monitors + 2x Retina). Without an exact
        // match, AppKit resamples the image in software for every menu bar copy on every update.
        let scales = Set(NSScreen.screens.map(\.backingScaleFactor) + [1, 2]).sorted()
        let image = NSImage(size: size)
        for scale in scales {
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                                             pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { continue }
            rep.size = size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            text.draw(at: origin, withAttributes: attrs)
            NSGraphicsContext.restoreGraphicsState()
            image.addRepresentation(rep)
        }
        image.isTemplate = true // menu bar tints it for light/dark automatically
        return image
    }

    private func percent(_ fraction: Double) -> Int {
        Int((min(max(fraction, 0), 1) * 100).rounded())
    }

    // MARK: - Menu

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self

        let statsItem = NSMenuItem()
        statsItem.view = statsView
        menu.addItem(statsItem)
        menu.addItem(.separator())

        loginItem.target = self
        menu.addItem(loginItem)
        menu.addItem(NSMenuItem(title: "Quit Glance", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        menuIsOpen = true
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        updateMenu(mem: stats.memory())
    }

    func menuDidClose(_ menu: NSMenu) {
        menuIsOpen = false
    }

    private func updateMenu(mem: MemoryUsage?) {
        let v = statsView
        if let c = lastCPU {
            v.set(Row.cpu.rawValue, "\(percent(c.total))%")
            v.set(Row.cpuSplit.rawValue, "\(percent(c.user))% / \(percent(c.system))%")
        }
        if let m = mem {
            v.set(Row.memory.rawValue, "\(gb(m.used)) / \(String(format: "%.0f", Double(m.total) / 1_073_741_824)) GB")
            v.set(Row.app.rawValue, "\(gb(m.app)) GB")
            v.set(Row.wired.rawValue, "\(gb(m.wired)) GB")
            v.set(Row.compressed.rawValue, "\(gb(m.compressed)) GB")
        }

        let pressure = stats.pressure()
        let color: NSColor = switch pressure {
        case .normal: .systemGreen
        case .warning: .systemOrange
        case .critical: .systemRed
        }
        v.set(Row.pressure.rawValue, pressure.rawValue, color: color)
        v.set(Row.swap.rawValue, swap(stats.swapUsed()))
    }

    private func gb(_ bytes: UInt64) -> String {
        String(format: "%.1f", Double(bytes) / 1_073_741_824)
    }

    private func swap(_ bytes: UInt64) -> String {
        let mb = Double(bytes) / 1_048_576
        return mb >= 1024 ? String(format: "%.1f GB", mb / 1024) : String(format: "%.0f MB", mb)
    }

    // MARK: - Launch at login

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            NSLog("Glance: launch at login failed: \(error.localizedDescription)")
        }
        if service.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
    }
}
