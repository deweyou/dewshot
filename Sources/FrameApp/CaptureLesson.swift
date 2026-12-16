import SwiftUI

struct CaptureLesson: View {
    let strings: AppStrings
    let toolbar: CaptureToolbarConfiguration
    private let region = CGRect(x: 80, y: 112, width: 420, height: 270)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()

    init(strings: AppStrings, toolbar: CaptureToolbarConfiguration) {
        self.strings = strings
        self.toolbar = CaptureToolbarConfiguration(order: toolbar.order, hidden: toolbar.hidden, showsLabels: false)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            let time = context.date.timeIntervalSince(start).truncatingRemainder(dividingBy: 5)
            let t = reduceMotion ? 1 : min(1, max(0, (time - 0.5) / 1.4))
            let progress = t * t * (3 - 2 * t)
            let selection = CGRect(origin: region.origin, size: CGSize(width: region.width * progress, height: region.height * progress))
            ZStack(alignment: .topLeading) {
                landscape
                ZStack(alignment: .topLeading) {
                    Path { path in
                        path.addRect(CGRect(x: 0, y: 0, width: 580, height: 610))
                        path.addRect(selection)
                    }
                    .fill(.black.opacity(0.32), style: FillStyle(eoFill: true))
                    if progress > 0 && progress < 1 {
                        Path(selection).stroke(.white.opacity(0.9))
                    } else if progress == 1 {
                        Path { path in
                            for corner in selectionChromeCornerPaths(in: region, lineWidth: 2.5) {
                                path.addLines(corner.points)
                            }
                        }
                        .stroke(.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                        .shadow(radius: 2)
                        LessonToolbar(strings: strings, toolbar: toolbar, region: region)
                            .fixedSize()
                            .allowsHitTesting(false)
                            .position(x: region.midX, y: region.maxY + 10 + toolbar.layout.height / 2)
                    }
                    Image(systemName: "cursorarrow")
                        .font(.system(size: 25)).foregroundStyle(.white)
                        .shadow(radius: 2)
                        .position(x: selection.maxX + 7, y: selection.maxY + 12)
                }
                .opacity(reduceMotion ? 1 : min(1, (5 - time) * 3, time * 4))
            }
        }
        .frame(width: 580, height: 610)
        .clipped()
        .accessibilityHidden(true)
    }

    private var landscape: some View {
        ZStack {
            LinearGradient(colors: [.indigo, Color(red: 0.88, green: 0.61, blue: 0.78), .orange],
                           startPoint: .top, endPoint: .bottom)
            Circle().fill(.yellow.opacity(0.32)).blur(radius: 36).frame(width: 154).position(x: 347, y: 246)
            Circle().fill(Color(red: 1, green: 0.93, blue: 0.77)).frame(width: 80).position(x: 347, y: 246)
            ForEach(0..<4) { i in
                let y = CGFloat(237 + i * 53)
                Path { p in
                    p.move(to: CGPoint(x: 0, y: y))
                    p.addCurve(to: CGPoint(x: 580, y: y - 26),
                               control1: CGPoint(x: 230, y: y + (i.isMultiple(of: 2) ? -115 : 170)),
                               control2: CGPoint(x: 325, y: y + (i.isMultiple(of: 2) ? 210 : -130)))
                    p.addLine(to: CGPoint(x: 580, y: 610))
                    p.addLine(to: CGPoint(x: 0, y: 610))
                }
                .fill(Color(red: 0.16, green: 0.12, blue: 0.43).opacity(0.32 + Double(i) * 0.18))
            }
            LinearGradient(colors: [.clear, Color(red: 0.07, green: 0.06, blue: 0.22)],
                           startPoint: UnitPoint(x: 0.5, y: 0.64), endPoint: .bottom)
        }
    }
}

private struct LessonToolbar: NSViewRepresentable {
    let strings: AppStrings
    let toolbar: CaptureToolbarConfiguration
    let region: CGRect

    func makeNSView(context: Context) -> NSStackView {
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 7
        let buttons = CaptureToolbarSample.make(configuration: toolbar, strings: strings)
        let size = HUDSizeControl(strings: strings)
        size.update(width: Int(region.width), height: Int(region.height), maximumWidth: 580,
                    maximumHeight: 610, isLocked: false, foregroundColor: .labelColor)
        stack.addArrangedSubview(capsule(buttons, width: buttons.fittingSize.width + toolbar.layout.horizontalPadding * 2))
        stack.addArrangedSubview(capsule(size, width: HUDSizeControl.preferredWidth))
        return stack
    }

    private func capsule(_ content: NSView, width: CGFloat) -> HUDGlassCapsule {
        let height = toolbar.layout.height
        let capsule = HUDGlassCapsule(cornerRadius: height / 2)
        capsule.controls.addSubview(content)
        content.translatesAutoresizingMaskIntoConstraints = false
        let inset = content is HUDSizeControl ? 0 : toolbar.layout.horizontalPadding
        NSLayoutConstraint.activate([
            capsule.widthAnchor.constraint(equalToConstant: width),
            capsule.heightAnchor.constraint(equalToConstant: height),
            content.leadingAnchor.constraint(equalTo: capsule.controls.leadingAnchor, constant: inset),
            content.trailingAnchor.constraint(equalTo: capsule.controls.trailingAnchor, constant: -inset),
            content.topAnchor.constraint(equalTo: capsule.controls.topAnchor),
            content.bottomAnchor.constraint(equalTo: capsule.controls.bottomAnchor)
        ])
        return capsule
    }

    func updateNSView(_ view: NSStackView, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSStackView, context: Context) -> CGSize? {
        nsView.fittingSize
    }
}
