import AppKit

/// One line of the top-apps list: icon, name, a bar relative to the top entry, the value,
/// and a quit button that appears on hover (only for apps that can be quit).
@MainActor
final class AppRowView: NSView {
    var onQuit: ((NSRunningApplication) -> Void)?

    private let iconView = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let valueLabel = NSTextField(labelWithString: "")
    private let bar = BarView()
    private let quitButton = NSButton()
    private let hoverBackground = NSView()
    private var app: NSRunningApplication?
    private var quittable = false
    private var hovering = false { didSet { updateHover() } }

    static let height: CGFloat = 26

    override init(frame: NSRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false

        hoverBackground.wantsLayer = true
        hoverBackground.layer?.cornerRadius = 5
        hoverBackground.isHidden = true

        iconView.imageScaling = .scaleProportionallyUpOrDown

        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        nameLabel.font = .systemFont(ofSize: NSFont.systemFontSize)
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        valueLabel.font = font
        valueLabel.alignment = .right

        quitButton.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Quit")
        quitButton.isBordered = false
        quitButton.contentTintColor = .secondaryLabelColor
        quitButton.target = self
        quitButton.action = #selector(quit)
        quitButton.toolTip = "Quit"
        quitButton.isHidden = true

        for v in [hoverBackground, iconView, nameLabel, quitButton, bar, valueLabel] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Self.height),
            hoverBackground.leadingAnchor.constraint(equalTo: leadingAnchor, constant: -6),
            hoverBackground.trailingAnchor.constraint(equalTo: trailingAnchor, constant: 6),
            hoverBackground.topAnchor.constraint(equalTo: topAnchor),
            hoverBackground.bottomAnchor.constraint(equalTo: bottomAnchor),

            iconView.leadingAnchor.constraint(equalTo: leadingAnchor),
            iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 18),
            iconView.heightAnchor.constraint(equalToConstant: 18),

            nameLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 8),
            nameLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: quitButton.leadingAnchor, constant: -6),

            quitButton.trailingAnchor.constraint(equalTo: bar.leadingAnchor, constant: -8),
            quitButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            quitButton.widthAnchor.constraint(equalToConstant: 16),

            bar.trailingAnchor.constraint(equalTo: valueLabel.leadingAnchor, constant: -8),
            bar.centerYAnchor.constraint(equalTo: centerYAnchor),
            bar.widthAnchor.constraint(equalToConstant: 64),
            bar.heightAnchor.constraint(equalToConstant: 4),

            valueLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
            valueLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            valueLabel.widthAnchor.constraint(equalToConstant: 62),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(name: String, icon: NSImage, value: String, fraction: Double, app: NSRunningApplication?, quittable: Bool) {
        if nameLabel.stringValue != name { nameLabel.stringValue = name; nameLabel.toolTip = name }
        if valueLabel.stringValue != value { valueLabel.stringValue = value }
        if iconView.image !== icon { iconView.image = icon }
        bar.fraction = fraction
        self.app = app
        self.quittable = quittable && app != nil
        updateHover()
    }

    // MARK: - Hover

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateHover()
    }

    private func updateHover() {
        hoverBackground.isHidden = !hovering
        effectiveAppearance.performAsCurrentDrawingAppearance {
            hoverBackground.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.07).cgColor
        }
        quitButton.isHidden = !(hovering && quittable)
        if let app { quitButton.toolTip = "Quit \(app.localizedName ?? "app")" }
    }

    @objc private func quit() {
        guard let app, quittable else { return }
        onQuit?(app)
    }
}

/// Thin horizontal bar; the filled part is relative to the top entry of the list.
@MainActor
final class BarView: NSView {
    var fraction: Double = 0 { didSet { if oldValue != fraction { needsDisplay = true } } }

    override func draw(_ dirtyRect: NSRect) {
        let track = NSBezierPath(roundedRect: bounds, xRadius: 2, yRadius: 2)
        NSColor.labelColor.withAlphaComponent(0.12).setFill()
        track.fill()
        let width = bounds.width * CGFloat(min(max(fraction, 0), 1))
        guard width > 0 else { return }
        let fill = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: max(width, 4), height: bounds.height), xRadius: 2, yRadius: 2)
        NSColor.controlAccentColor.setFill()
        fill.fill()
    }
}
