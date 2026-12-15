import SwiftUI

struct CaptureToolbarSettings: View {
    let strings: AppStrings
    @AppStorage(SettingsStore.automaticScrollingKey) private var automaticScrolling = true
    @Binding var configuration: CaptureToolbarConfiguration
    private let rowHeight = SettingsGroupMetrics.rowMinHeight

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsControlGroup {
                CaptureToolbarPreview(configuration: configuration, strings: strings)
                    .id(configuration)
                    .fixedSize()
                    .padding(.horizontal, configuration.layout.horizontalPadding)
                    .background(.background, in: Capsule())
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(.primary.opacity(0.1), lineWidth: 1))
                    .frame(maxWidth: .infinity, minHeight: 68)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                SettingsControlDivider()

                SettingsControlRow(strings.captureToolbarShowLabels) {
                    Toggle(strings.captureToolbarShowLabels, isOn: $configuration.showsLabels)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
            }

            VStack(spacing: 6) {
                HStack {
                    heading(strings.toolbarButtonsTitle)
                    Spacer()
                    Button {
                        configuration = .init()
                    } label: {
                        Label(strings.captureToolbarReset, systemImage: "arrow.counterclockwise")
                            .labelStyle(.iconOnly)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .padding(.trailing, SettingsGroupMetrics.horizontalPadding)
                    .help(strings.captureToolbarReset)
                    .accessibilityLabel(strings.captureToolbarReset)
                    .disabled(configuration == CaptureToolbarConfiguration())
                }
                List {
                    ForEach(configuration.order) { action in
                        actionRow(action)
                            .listRowInsets(EdgeInsets(top: 3, leading: 0, bottom: 3, trailing: 0))
                    }
                    .onMove { configuration.move(from: $0, to: $1) }
                }
                .listStyle(.plain)
                .environment(\.defaultMinListRowHeight, rowHeight)
                .scrollContentBackground(.hidden)
                .background(.primary.opacity(0.038), in: RoundedRectangle(cornerRadius: SettingsGroupMetrics.cornerRadius))
                .frame(height: rowHeight * CGFloat(configuration.order.count) + 4)
            }

            VStack(alignment: .leading, spacing: 6) {
                heading(strings.scrollingScreenshotAction)
                SettingsControlGroup {
                    SettingsControlRow(strings.scrollingScreenshotAutoScroll) {
                        Toggle(strings.scrollingScreenshotAutoScroll, isOn: $automaticScrolling)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                }
                Text(strings.language == .zhHans
                     ? "开始长截图后，自动向下滚动页面。"
                     : "Scroll down automatically when a scrolling capture starts.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(.system(size: SettingsTypographyMetrics.sectionFontSize, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.leading, 2)
            .accessibilityAddTraits(.isHeader)
    }

    private func actionRow(_ action: CaptureToolbarAction) -> some View {
        let visible = !configuration.hidden.contains(action)
        let lastVisible = visible && configuration.visible.count == 1
        return HStack(spacing: 8) {
            Toggle(action.title(strings), isOn: Binding(
                get: { !configuration.hidden.contains(action) },
                set: { configuration.setVisible($0, for: action) }
            ))
            .toggleStyle(CircularCheckboxStyle())
            .disabled(lastVisible)
            .help(lastVisible ? strings.toolbarMinimumHint : action.title(strings))
            .accessibilityIdentifier("toolbar.visibility.\(action.rawValue)")
            Image(systemName: action.symbol)
                .font(.system(size: 15, weight: .medium))
                .frame(width: 22)
                .accessibilityHidden(true)
            Text(action.title(strings))
                .font(.system(size: SettingsTypographyMetrics.rowFontSize, weight: .medium))
            Spacer()
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.secondary)
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
                .help(strings.toolbarDragHint)
                .accessibilityHidden(true)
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

private struct CircularCheckboxStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            Image(systemName: configuration.isOn ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(configuration.isOn ? Color.accentColor : Color.secondary)
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(.checkbox)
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
