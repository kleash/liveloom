import SwiftUI

/// The main screen's tabs; each opens its panel above the toolbar.
enum EditorTab: String, CaseIterable {
    case layout = "Layout", style = "Style", text = "Text", magic = "Magic"

    var symbol: String {
        switch self {
        case .layout: "square.grid.2x2"
        case .style: "paintpalette"
        case .text: "textformat"
        case .magic: "wand.and.stars"
        }
    }
}

struct TabButton: View {
    let tab: EditorTab
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: tab.symbol).font(.title3).frame(height: 24).symbolEffect(.bounce, value: selected)
                Text(tab.rawValue).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(selected ? Color.loomOrange : .primary)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.rawValue)
        .accessibilityHint(selected ? "Closes its panel." : "Opens its panel above the toolbar.")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("tab-\(tab.rawValue.lowercased())")
    }
}

/// A label's title and icon, or just its icon when space is short (the title stays its accessibility label).
struct FitLabel: LabelStyle {
    let iconOnly: Bool

    func makeBody(configuration: Configuration) -> some View {
        if iconOnly { configuration.icon } else { Label(configuration) }
    }
}

/// A small heading over a control in a panel.
struct PanelLabel: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase).accessibilityHidden(true)
    }
}
