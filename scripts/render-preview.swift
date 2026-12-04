// Renders the README preview images (assets/preview-dark.png and assets/preview-light.png)
// from the real panel view, fed with illustrative values for Apple's own apps.
// Usage: make preview
import AppKit

MainActor.assumeIsolated {
    _ = NSApplication.shared
    let out = CommandLine.arguments[1]
    let GB: UInt64 = 1_073_741_824, MB: UInt64 = 1_048_576
    func icon(_ path: String) -> NSImage { let i = NSWorkspace.shared.icon(forFile: path); i.size = NSSize(width: 18, height: 18); return i }
    let demo: [(String, String, Double, UInt64)] = [
        ("Safari", "/Applications/Safari.app", 0.124, 3 * GB + 300 * MB),
        ("Music", "/System/Applications/Music.app", 0.031, 640 * MB),
        ("Photos", "/System/Applications/Photos.app", 0.026, 1 * GB + 100 * MB),
        ("Mail", "/System/Applications/Mail.app", 0.012, 820 * MB),
        ("Messages", "/System/Applications/Messages.app", 0.009, 410 * MB),
        ("Notes", "/System/Applications/Notes.app", 0.006, 290 * MB),
        ("Finder", "/System/Library/CoreServices/Finder.app", 0.004, 230 * MB),
        ("Calendar", "/System/Applications/Calendar.app", 0.002, 180 * MB),
    ]
    let apps = demo.enumerated().map { i, d in
        AppUsage(id: d.0, name: d.0, icon: icon(d.1), cpu: d.2, memory: d.3, app: i == 1 ? NSRunningApplication.current : nil)
    }

    @MainActor func scene(dark: Bool, path: String) {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
        let panel = PanelViewController()
        panel.canQuit = { _ in true }
        let pv = panel.view
        pv.appearance = appearance
        panel.update(cpu: CPUUsage(user: 0.24, system: 0.10),
                     memory: MemoryUsage(total: 16 * GB, app: 6 * GB + 100 * MB, wired: 2 * GB + 300 * MB, compressed: 2 * GB + 500 * MB),
                     pressure: .normal, swapBytes: 512 * MB)
        panel.update(apps: apps)
        panel.setLoginEnabled(true)
        pv.layoutSubtreeIfNeeded()
        let panelSize = pv.fittingSize

        let barH: CGFloat = 28, pad: CGFloat = 24, gap: CGFloat = 8
        let width: CGFloat = panelSize.width + 160
        let height = barH + gap + panelSize.height + pad
        let root = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        root.appearance = appearance
        root.wantsLayer = true
        root.layer?.backgroundColor = (dark ? NSColor(srgbRed: 0.11, green: 0.14, blue: 0.13, alpha: 1) : NSColor(srgbRed: 0.84, green: 0.88, blue: 0.86, alpha: 1)).cgColor

        // Menu bar strip
        let bar = NSView(frame: NSRect(x: 0, y: height - barH, width: width, height: barH))
        bar.wantsLayer = true
        bar.layer?.backgroundColor = (dark ? NSColor(white: 0, alpha: 0.55) : NSColor(white: 1, alpha: 0.6)).cgColor
        root.addSubview(bar)
        let fg: NSColor = dark ? .white : .black
        let titleFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        let clock = NSTextField(labelWithString: "Fri 4 Dec  10:12")
        clock.font = .systemFont(ofSize: 13); clock.textColor = fg; clock.sizeToFit()
        clock.frame.origin = NSPoint(x: width - clock.frame.width - 14, y: (barH - clock.frame.height) / 2)
        bar.addSubview(clock)
        let title = NSTextField(labelWithString: "CPU 34%  RAM 68%")
        title.font = titleFont; title.textColor = fg; title.sizeToFit()
        let pillW = title.frame.width + 16
        let pillX = width - clock.frame.width - 14 - 22 - pillW
        let pill = NSView(frame: NSRect(x: pillX, y: 3, width: pillW, height: barH - 6))
        pill.wantsLayer = true; pill.layer?.cornerRadius = 5
        pill.layer?.backgroundColor = (dark ? NSColor(white: 1, alpha: 0.2) : NSColor(white: 0, alpha: 0.1)).cgColor
        bar.addSubview(pill)
        title.frame.origin = NSPoint(x: pillX + 8, y: (barH - title.frame.height) / 2)
        bar.addSubview(title)

        // Popover body
        let pop = NSView(frame: NSRect(x: pillX + pillW / 2 - panelSize.width / 2 - 40, y: pad, width: panelSize.width, height: panelSize.height))
        pop.wantsLayer = true
        pop.layer?.cornerRadius = 12
        pop.layer?.borderWidth = 0.5
        pop.layer?.borderColor = (dark ? NSColor(white: 1, alpha: 0.15) : NSColor(white: 0, alpha: 0.12)).cgColor
        pop.layer?.backgroundColor = (dark ? NSColor(white: 0.17, alpha: 1) : NSColor(white: 0.97, alpha: 1)).cgColor
        root.addSubview(pop)
        pv.frame = pop.bounds
        pop.addSubview(pv)
        root.layoutSubtreeIfNeeded()

        // Hover state on the second row, to show the quit button
        @MainActor func rows(_ v: NSView) -> [AppRowView] { v.subviews.flatMap { ($0 as? AppRowView).map { [$0] } ?? rows($0) } }
        if let row = rows(pv).filter({ !$0.isHidden }).dropFirst().first,
           let e = NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil) {
            row.mouseEntered(with: e)
        }

        let scale: CGFloat = 2
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = root.bounds.size
        root.cacheDisplay(in: root.bounds, to: rep)
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
        print("wrote", path, Int(width * scale), "x", Int(height * scale))
    }
    scene(dark: true, path: NSTemporaryDirectory() + "glance-warmup.png") // first pass loads the app icons, which macOS fetches lazily
    scene(dark: true, path: out + "/preview-dark.png")
    scene(dark: false, path: out + "/preview-light.png")
}
