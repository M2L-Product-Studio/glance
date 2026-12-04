import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    /// Seconds between samples. This is the main knob for resource usage.
    private let interval: TimeInterval = 2

    private let stats = SystemStats()
    private let processes = ProcessMonitor()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let panel = PanelViewController()
    private var timer: Timer?
    private var lastTitle = ""
    private var panelIsOpen = false
    private var lastCPU: CPUUsage?
    private var shownCPU: Int?
    private var shownCPUAt = Date.distantPast
    private var shownRAM: Int?

    private let titleFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    private lazy var titleWidth: CGFloat = ceil(("CPU 100%  RAM 100%" as NSString).size(withAttributes: [.font: titleFont]).width)

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Fixed width sized for the widest value, so the menu bar never shifts as numbers change.
        statusItem.length = titleWidth + 8
        if let button = statusItem.button {
            button.imagePosition = .imageOnly
            button.target = self
            button.action = #selector(togglePanel)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        popover.contentViewController = panel
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
        configurePanel()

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
        RunLoop.main.add(t, forMode: .common) // keep ticking while the panel is open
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

        if panelIsOpen { refreshPanel(memory: mem) }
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

    // MARK: - Panel

    private func configurePanel() {
        panel.canQuit = { [unowned self] app in processes.canQuit(app) }
        panel.onSortChanged = { [unowned self] in refreshPanel(memory: stats.memory(), sampleProcesses: false) }
        panel.onQuitApp = { [unowned self] app in
            app.terminate() // asks the app to quit normally, so it can offer to save documents
            perform(#selector(refreshAfterQuit), with: nil, afterDelay: 1, inModes: [.common])
        }
        panel.onToggleLogin = { [unowned self] in toggleLogin() }
        panel.onOpenActivityMonitor = { [unowned self] in
            popover.performClose(nil)
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"),
                                               configuration: NSWorkspace.OpenConfiguration())
        }
        panel.onQuit = { NSApp.terminate(nil) }
    }

    @objc private func togglePanel() {
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        guard let button = statusItem.button else { return }
        NSApp.activate(ignoringOtherApps: true) // lets the transient popover close on outside clicks
        panelIsOpen = true
        processes.reset()
        _ = panel.view // loads the view (loadViewIfNeeded is macOS 14+)
        panel.setLoginEnabled(SMAppService.mainApp.status == .enabled)
        refreshPanel(memory: stats.memory()) // first process sample: memory is ready, CPU needs a second one
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        perform(#selector(refreshSoon), with: nil, afterDelay: 1, inModes: [.common])
    }

    @objc private func refreshSoon() {
        guard panelIsOpen else { return }
        refreshPanel(memory: stats.memory())
    }

    @objc private func refreshAfterQuit() {
        guard panelIsOpen else { return }
        refreshPanel(memory: stats.memory())
    }

    private var lastApps: [AppUsage] = []

    private func refreshPanel(memory: MemoryUsage?, sampleProcesses: Bool = true) {
        panel.update(cpu: lastCPU, memory: memory, pressure: stats.pressure(), swapBytes: stats.swapUsed())
        if sampleProcesses { lastApps = processes.sample() }
        panel.update(apps: lastApps)
    }

    func popoverDidClose(_ notification: Notification) {
        panelIsOpen = false
        lastApps = []
        processes.reset() // nothing about other processes is kept while the panel is closed
        NSObject.cancelPreviousPerformRequests(withTarget: self)
    }

    // MARK: - Launch at login

    private func toggleLogin() {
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
        panel.setLoginEnabled(service.status == .enabled)
    }
}
