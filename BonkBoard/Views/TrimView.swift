import SwiftUI

/// A waveform with a start and an end handle.
struct TrimView: View {
    let peaks: [Float]
    let duration: Double
    @Binding var start: Double
    @Binding var end: Double
    var tint: Color = .accentColor

    private let minGap = 0.05
    private let handleWidth: CGFloat = 22

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width - handleWidth * 2)
            let x0 = handleWidth + CGFloat(start / max(duration, 0.001)) * width
            let x1 = handleWidth + CGFloat(end / max(duration, 0.001)) * width
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 10).fill(Color.gray.opacity(0.15))
                Canvas { ctx, size in
                    guard !peaks.isEmpty else { return }
                    let step = width / CGFloat(peaks.count)
                    for (i, p) in peaks.enumerated() {
                        let x = handleWidth + CGFloat(i) * step
                        let h = max(2, CGFloat(p) * (size.height - 12))
                        let inside = x >= x0 && x <= x1
                        let rect = CGRect(x: x, y: (size.height - h) / 2, width: max(1, step * 0.7), height: h)
                        ctx.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(inside ? tint : Color.gray.opacity(0.45)))
                    }
                }
                handle(systemName: "chevron.compact.left")
                    .position(x: x0 - handleWidth / 2, y: geo.size.height / 2)
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("trim")).onChanged { g in
                        let t = Double((g.location.x + handleWidth / 2 - handleWidth) / width) * duration
                        start = min(max(0, t), end - minGap)
                    })
                    .accessibilityLabel("Trim start")
                handle(systemName: "chevron.compact.right")
                    .position(x: x1 + handleWidth / 2, y: geo.size.height / 2)
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("trim")).onChanged { g in
                        let t = Double((g.location.x - handleWidth / 2 - handleWidth) / width) * duration
                        end = max(min(duration, t), start + minGap)
                    })
                    .accessibilityLabel("Trim end")
            }
            .coordinateSpace(name: "trim")
        }
        .frame(height: 96)
    }

    private func handle(systemName: String) -> some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(tint)
            .frame(width: handleWidth, height: 96)
            .overlay(Image(systemName: systemName).font(.title3.weight(.bold)).foregroundStyle(.white))
            .contentShape(Rectangle().inset(by: -12))
    }
}
