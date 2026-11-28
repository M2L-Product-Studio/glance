import AppKit

/// Non-interactive block shown at the top of the menu: label on the left, value on the right.
/// A plain view (instead of menu items) so rows don't highlight on hover.
final class StatsView: NSView {
    struct Row {
        let label: String
        let secondary: Bool
        var separatorAfter = false
    }

    private var values: [NSTextField] = []
    private let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)

    init(rows: [Row], width: CGFloat = 250) {
        super.init(frame: .zero)

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 3
        stack.translatesAutoresizingMaskIntoConstraints = false

        for row in rows {
            let color: NSColor = row.secondary ? .secondaryLabelColor : .labelColor
            let label = field(row.label, color: color, alignment: .left)
            let value = field("–", color: color, alignment: .right)
            values.append(value)

            let line = NSStackView(views: [label, value])
            line.distribution = .fill
            label.setContentHuggingPriority(.defaultHigh, for: .horizontal)
            value.setContentHuggingPriority(.defaultLow, for: .horizontal)
            stack.addArrangedSubview(line)
            line.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true

            if row.separatorAfter {
                let sep = NSBox()
                sep.boxType = .separator
                stack.addArrangedSubview(sep)
                sep.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
                stack.setCustomSpacing(6, after: line)
                stack.setCustomSpacing(6, after: sep)
            }
        }

        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            widthAnchor.constraint(equalToConstant: width),
        ])
        frame.size = fittingSize
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func set(_ index: Int, _ text: String, color: NSColor? = nil) {
        guard values.indices.contains(index) else { return }
        let field = values[index]
        if field.stringValue != text { field.stringValue = text }
        if let color { field.textColor = color }
    }

    private func field(_ text: String, color: NSColor, alignment: NSTextAlignment) -> NSTextField {
        let f = NSTextField(labelWithString: text)
        f.font = font
        f.textColor = color
        f.alignment = alignment
        return f
    }
}
