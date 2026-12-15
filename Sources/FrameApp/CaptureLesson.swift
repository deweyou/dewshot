import SwiftUI

struct CaptureLesson: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            let time = context.date.timeIntervalSince(start).truncatingRemainder(dividingBy: 5)
            let t = reduceMotion ? 1 : min(1, max(0, (time - 0.5) / 1.4))
            let progress = t * t * (3 - 2 * t)
            let selection = CGRect(x: 128, y: 62, width: 324 * progress, height: 184 * progress)
            ZStack(alignment: .topLeading) {
                landscape
                ZStack(alignment: .topLeading) {
                    Path { path in
                        path.addRect(CGRect(x: 0, y: 0, width: 580, height: 340))
                        path.addRect(selection)
                    }
                    .fill(.black.opacity(0.32), style: FillStyle(eoFill: true))
                    if progress > 0 {
                        Rectangle().stroke(.white, lineWidth: 1.5)
                            .frame(width: selection.width, height: selection.height)
                            .position(x: selection.midX, y: selection.midY)
                        ForEach(0..<4) { i in
                            Circle().fill(.white).frame(width: 8)
                                .position(x: i.isMultiple(of: 2) ? selection.minX : selection.maxX,
                                          y: i < 2 ? selection.minY : selection.maxY)
                        }
                    }
                    HStack(spacing: 20) {
                        ForEach(["pencil.tip", "arrow.up.right", "character.textbox", "square.on.square", "checkmark"], id: \.self) {
                            Image(systemName: $0)
                        }
                    }
                    .font(.system(size: 16, weight: .medium))
                    .padding(.horizontal, 20).frame(height: 42)
                    .background(.regularMaterial, in: Capsule())
                    .shadow(radius: 10, y: 4)
                    .position(x: 290, y: 282)
                    .opacity(reduceMotion ? 1 : min(1, max(0, (time - 1.9) * 5)))
                    Image(systemName: "cursorarrow")
                        .font(.system(size: 25)).foregroundStyle(.white)
                        .shadow(radius: 2)
                        .position(x: selection.maxX + 7, y: selection.maxY + 12)
                }
                .opacity(reduceMotion ? 1 : min(1, (5 - time) * 3, time * 4))
            }
        }
        .frame(width: 580, height: 340)
        .clipped()
        .accessibilityHidden(true)
    }

    private var landscape: some View {
        ZStack {
            LinearGradient(colors: [.indigo, Color(red: 0.88, green: 0.61, blue: 0.78), .orange],
                           startPoint: .top, endPoint: .bottom)
            Circle().fill(.yellow.opacity(0.32)).blur(radius: 36).frame(width: 154).position(x: 347, y: 153)
            Circle().fill(Color(red: 1, green: 0.93, blue: 0.77)).frame(width: 80).position(x: 347, y: 153)
            ForEach(0..<4) { i in
                let y = CGFloat(145 + i * 39)
                Path { p in
                    p.move(to: CGPoint(x: 0, y: y))
                    p.addCurve(to: CGPoint(x: 580, y: y - 26),
                               control1: CGPoint(x: 230, y: y + (i.isMultiple(of: 2) ? -115 : 170)),
                               control2: CGPoint(x: 325, y: y + (i.isMultiple(of: 2) ? 210 : -130)))
                    p.addLine(to: CGPoint(x: 580, y: 340))
                    p.addLine(to: CGPoint(x: 0, y: 340))
                }
                .fill(Color(red: 0.16, green: 0.12, blue: 0.43).opacity(0.32 + Double(i) * 0.18))
            }
        }
    }
}
