import SwiftUI

struct CaptureToolbarSettings: View {
    let strings: AppStrings
    @Binding var configuration: CaptureToolbarConfiguration
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(strings.captureToolbarTitle)
                .font(.system(size: 18, weight: .semibold))

            CaptureToolbarPreview(configuration: configuration, strings: strings)
                .id(configuration)
                .fixedSize()
                .padding(.horizontal, configuration.layout.horizontalPadding)
                .background(.primary.opacity(0.04), in: Capsule())
                .clipShape(Capsule())
                .overlay(Capsule().strokeBorder(.primary.opacity(0.1), lineWidth: 1))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            HStack {
                Text(strings.captureToolbarShowLabels)
                Spacer()
                Toggle(strings.captureToolbarShowLabels, isOn: $configuration.showsLabels)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(strings.captureToolbarInstructions)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                List {
                    ForEach(configuration.order) { action in
                        actionRow(action)
                    }
                    .onMove { configuration.move(from: $0, to: $1) }
                }
                .listStyle(.plain)
                .environment(\.defaultMinListRowHeight, 34)
                .scrollContentBackground(.hidden)
                .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
                .frame(height: 208)
            }

            HStack {
                Button(strings.captureToolbarReset) { configuration = .init() }
                    .disabled(configuration == CaptureToolbarConfiguration())
                Spacer()
                Button(strings.done) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    private func actionRow(_ action: CaptureToolbarAction) -> some View {
        let visible = !configuration.hidden.contains(action)
        return HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Image(systemName: action.symbol)
                .frame(width: 20)
                .accessibilityHidden(true)
            Text(action.title(strings))
            Spacer()
            Toggle(action.title(strings), isOn: Binding(
                get: { !configuration.hidden.contains(action) },
                set: { configuration.setVisible($0, for: action) }
            ))
            .labelsHidden()
            .toggleStyle(.checkbox)
            .disabled(visible && configuration.visible.count == 1)
        }
        .foregroundStyle(visible ? .primary : .secondary)
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Text(strings.toolbarMoveUp)) {
            if let index = configuration.order.firstIndex(of: action), index > 0 {
                configuration.move(from: IndexSet(integer: index), to: index - 1)
            }
        }
        .accessibilityAction(named: Text(strings.toolbarMoveDown)) {
            if let index = configuration.order.firstIndex(of: action), index + 1 < configuration.order.count {
                configuration.move(from: IndexSet(integer: index), to: index + 2)
            }
        }
    }
}

private struct CaptureToolbarPreview: NSViewRepresentable {
    let configuration: CaptureToolbarConfiguration
    let strings: AppStrings

    func makeNSView(context: Context) -> NSStackView {
        CaptureToolbarSample.make(configuration: configuration, strings: strings)
    }

    func updateNSView(_ view: NSStackView, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSStackView, context: Context) -> CGSize? {
        nsView.fittingSize
    }
}
