import SwiftUI

/// A symbol, a name, and one control.
struct PanelRow<Control: View>: View {
    static var textInset: CGFloat { 32 }

    let title: String
    let symbol: String
    var detail: String?
    @ViewBuilder let control: Control

    init(_ title: String, symbol: String, detail: String? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.symbol = symbol
        self.detail = detail
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
                .frame(width: 20)
                .padding(.trailing, Self.textInset - 20)
                .accessibilityHidden(true)
            Text(title)
            Spacer(minLength: 8)
            if let detail {
                Text(detail)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 10)
            }
            control
        }
        .frame(minHeight: 22)
    }
}

extension PanelRow where Control == AnyView {
    init(_ title: String, symbol: String, detail: String? = nil, isOn: Binding<Bool>) {
        self.init(title, symbol: symbol, detail: detail) {
            AnyView(Toggle(title, isOn: isOn).labelsHidden().toggleStyle(AccentSwitch()).controlSize(.small))
        }
    }
}
