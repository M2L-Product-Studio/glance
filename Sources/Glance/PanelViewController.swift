import AppKit

/// Content of the popover that opens from the menu bar item:
/// system summary, a CPU / Memory switch, the top apps, and the app controls.
@MainActor
final class PanelViewController: NSViewController {
    enum Sort: Int { case cpu = 0, memory = 1 }

    var onSortChanged: (() -> Void)?
    var onQuitApp: ((NSRunningApplication) -> Void)?
    var onToggleLogin: (() -> Void)?
    var onOpenActivityMonitor: (() -> Void)?
    var onQuit: (() -> Void)?
    var canQuit: ((NSRunningApplication) -> Bool) = { _ in true }

    static let width: CGFloat = 320
    private static let maxRows = 8
    private static let sortKey = "topAppsSort"

    private(set) var sort: Sort = Sort(rawValue: UserDefaults.standard.integer(forKey: sortKey)) ?? .cpu

    private enum Row: Int { case cpu, memory, pressure, swap }
    private let stats = StatsView(rows: [
        .init(label: "CPU", secondary: false),
        .init(label: "Memory", secondary: false),
        .init(label: "Pressure", secondary: true),
        .init(label: "Swap", secondary: true),
    ], width: PanelViewController.width)

    private let segmented = NSSegmentedControl(labels: ["CPU", "Memory"], trackingMode: .selectOne, target: nil, action: nil)
    private let rowsStack = NSStackView()
    private var rows: [AppRowView] = []
    private let placeholder = NSTextField(labelWithString: "Measuring…")
    private let footnote = NSTextField(labelWithString: "Your apps only. System processes need admin rights.")
    private let loginCheckbox = NSButton(checkboxWithTitle: "Open at Login", target: nil, action: nil)

    override func loadView() {
        let inset: CGFloat = 14
        let contentWidth = Self.width - inset * 2

        segmented.selectedSegment = sort.rawValue
        segmented.target = self
        segmented.action = #selector(sortChanged)
        segmented.segmentDistribution = .fillEqually
        segmented.translatesAutoresizingMaskIntoConstraints = false

        rowsStack.orientation = .vertical
        rowsStack.alignment = .leading
        rowsStack.spacing = 0
        rowsStack.translatesAutoresizingMaskIntoConstraints = false
        for _ in 0..<Self.maxRows {
            let row = AppRowView()
            row.onQuit = { [weak self] app in self?.onQuitApp?(app) }
            rows.append(row)
            rowsStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true
        }

        placeholder.textColor = .secondaryLabelColor
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        footnote.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        footnote.textColor = .tertiaryLabelColor
        footnote.translatesAutoresizingMaskIntoConstraints = false

        let activity = NSButton(title: "Activity Monitor", target: self, action: #selector(openActivityMonitor))
        let quit = NSButton(title: "Quit Glance", target: self, action: #selector(quitGlance))
        loginCheckbox.target = self
        loginCheckbox.action = #selector(toggleLogin)
        for b in [activity, quit, loginCheckbox] { b.controlSize = .small; b.font = .systemFont(ofSize: NSFont.smallSystemFontSize) }
        activity.bezelStyle = .rounded
        quit.bezelStyle = .rounded

        let footer = NSStackView(views: [activity, NSView(), quit])
        footer.orientation = .horizontal
        footer.spacing = 8
        footer.translatesAutoresizingMaskIntoConstraints = false
        loginCheckbox.translatesAutoresizingMaskIntoConstraints = false

        let topSeparator = separator()
        let bottomSeparator = separator()

        let root = NSView()
        for v in [stats, topSeparator, segmented, rowsStack, placeholder, footnote, bottomSeparator, loginCheckbox, footer] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(v)
        }

        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: Self.width),

            stats.topAnchor.constraint(equalTo: root.topAnchor, constant: 8),
            stats.leadingAnchor.constraint(equalTo: root.leadingAnchor),

            topSeparator.topAnchor.constraint(equalTo: stats.bottomAnchor, constant: 8),
            topSeparator.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            topSeparator.widthAnchor.constraint(equalToConstant: contentWidth),

            segmented.topAnchor.constraint(equalTo: topSeparator.bottomAnchor, constant: 12),
            segmented.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            segmented.widthAnchor.constraint(equalToConstant: contentWidth),

            rowsStack.topAnchor.constraint(equalTo: segmented.bottomAnchor, constant: 8),
            rowsStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            rowsStack.heightAnchor.constraint(equalToConstant: AppRowView.height * CGFloat(Self.maxRows)),

            placeholder.centerXAnchor.constraint(equalTo: rowsStack.centerXAnchor),
            placeholder.centerYAnchor.constraint(equalTo: rowsStack.centerYAnchor),
            placeholder.leadingAnchor.constraint(greaterThanOrEqualTo: root.leadingAnchor, constant: inset),

            footnote.topAnchor.constraint(equalTo: rowsStack.bottomAnchor, constant: 6),
            footnote.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            footnote.widthAnchor.constraint(lessThanOrEqualToConstant: contentWidth),

            bottomSeparator.topAnchor.constraint(equalTo: footnote.bottomAnchor, constant: 10),
            bottomSeparator.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            bottomSeparator.widthAnchor.constraint(equalToConstant: contentWidth),

            loginCheckbox.topAnchor.constraint(equalTo: bottomSeparator.bottomAnchor, constant: 10),
            loginCheckbox.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),

            footer.topAnchor.constraint(equalTo: loginCheckbox.bottomAnchor, constant: 10),
            footer.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            footer.widthAnchor.constraint(equalToConstant: contentWidth),
            footer.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12),
        ])

        view = root
        showPlaceholder(true)
    }

    // MARK: - Updates

    func update(cpu: CPUUsage?, memory: MemoryUsage?, pressure: MemoryPressure, swapBytes: UInt64) {
        if let cpu {
            stats.set(Row.cpu.rawValue, "\(Format.percent(cpu.total))  (\(Format.percent(cpu.user)) user · \(Format.percent(cpu.system)) sys)")
        }
        if let m = memory {
            stats.set(Row.memory.rawValue, "\(Format.gigabytes(m.used)) / \(String(format: "%.0f", Double(m.total) / 1_073_741_824)) GB")
        }
        let color: NSColor = switch pressure {
        case .normal: .systemGreen
        case .warning: .systemOrange
        case .critical: .systemRed
        }
        stats.set(Row.pressure.rawValue, pressure.rawValue, color: color)
        stats.set(Row.swap.rawValue, Format.bytes(swapBytes))
    }

    func update(apps: [AppUsage]) {
        let sorted: [(AppUsage, Double)]
        switch sort {
        case .cpu:
            sorted = apps.compactMap { a in a.cpu.map { (a, $0) } }
                .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.memory > $1.0.memory }
        case .memory:
            sorted = apps.map { ($0, Double($0.memory)) }.sorted { $0.1 > $1.1 }
        }
        let top = Array(sorted.prefix(Self.maxRows))
        showPlaceholder(top.isEmpty)
        let maxValue = max(top.first?.1 ?? 0, sort == .cpu ? 0.001 : 1)

        for (i, row) in rows.enumerated() {
            guard i < top.count else { row.isHidden = true; continue }
            let (app, value) = top[i]
            row.isHidden = false
            row.configure(
                name: app.name,
                icon: app.icon,
                value: sort == .cpu ? Format.percentPrecise(value) : Format.bytes(app.memory),
                fraction: value / maxValue,
                app: app.app,
                quittable: app.app.map(canQuit) ?? false
            )
        }
    }

    func setLoginEnabled(_ enabled: Bool) {
        loginCheckbox.state = enabled ? .on : .off
    }

    private func showPlaceholder(_ show: Bool) {
        placeholder.isHidden = !show
        if show { rows.forEach { $0.isHidden = true } }
    }

    private func separator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        return box
    }

    // MARK: - Actions

    @objc private func sortChanged() {
        sort = Sort(rawValue: segmented.selectedSegment) ?? .cpu
        UserDefaults.standard.set(sort.rawValue, forKey: Self.sortKey)
        onSortChanged?()
    }

    @objc private func toggleLogin() { onToggleLogin?() }
    @objc private func openActivityMonitor() { onOpenActivityMonitor?() }
    @objc private func quitGlance() { onQuit?() }
}

/// Number formatting shared by the panel.
enum Format {
    static func percent(_ fraction: Double) -> String {
        "\(Int((min(max(fraction, 0), 1) * 100).rounded()))%"
    }

    static func percentPrecise(_ fraction: Double) -> String {
        String(format: "%.1f%%", min(max(fraction, 0), 1) * 100)
    }

    static func gigabytes(_ bytes: UInt64) -> String {
        String(format: "%.1f", Double(bytes) / 1_073_741_824)
    }

    static func bytes(_ bytes: UInt64) -> String {
        let mb = Double(bytes) / 1_048_576
        return mb >= 1024 ? String(format: "%.1f GB", mb / 1024) : String(format: "%.0f MB", mb)
    }
}
