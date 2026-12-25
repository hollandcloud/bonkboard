import SwiftUI

extension Color {
    init(hex: String) {
        var value: UInt64 = 0
        Scanner(string: hex.replacingOccurrences(of: "#", with: "")).scanHexInt64(&value)
        self.init(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}

/// A round arcade push button: dark base ring, coloured dome that sinks when pressed.
struct ArcadeButtonStyle: ButtonStyle {
    let color: Color
    var lit = false
    var playback: Playback?
    /// Set briefly by `ArcadeButton` on every tap. A scroll view holds back a touch for a
    /// moment before a button sees it, so a quick tap never shows `isPressed` at all.
    var bonk = false

    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed || bonk
        ArcadeDome(color: color, pressed: down, lit: lit, playback: playback)
            .contentShape(Circle())
            .animation(down ? .easeOut(duration: 0.035) : .spring(response: 0.2, dampingFraction: 0.45), value: down)
    }
}

/// An arcade button that visibly goes down on every tap, with a tick of haptic feedback.
struct ArcadeButton: View {
    let color: Color
    var lit = false
    /// While the sound plays: draws the ring that runs down around the button.
    var playback: Playback?
    let action: () -> Void
    @State private var bonk = false

    var body: some View {
        Button {
            Haptics.bonk()
            action()
            bonk = true
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 110_000_000)
                bonk = false
            }
        } label: { Color.clear }
        .buttonStyle(ArcadeButtonStyle(color: color, lit: lit || playback != nil, playback: playback, bonk: bonk))
    }
}

enum Haptics {
    static func bonk() {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.9)
        #endif
    }
}

struct ArcadeDome: View {
    let color: Color
    var pressed = false
    var lit = false
    var playback: Playback?

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let travel = size * 0.085
            ZStack {
                // Base ring
                Circle()
                    .fill(LinearGradient(colors: [Color(white: 0.32), Color(white: 0.10)], startPoint: .top, endPoint: .bottom))
                    .shadow(color: .black.opacity(0.45), radius: size * 0.05, y: size * 0.04)
                Circle()
                    .fill(Color.black.opacity(0.55))
                    .padding(size * 0.07)
                // Time left: a ring around the button that runs down from full to nothing
                if let playback {
                    TimelineView(.animation) { timeline in
                        Circle()
                            .trim(from: 0, to: playback.remaining(at: timeline.date))
                            .stroke(Color.white, style: StrokeStyle(lineWidth: size * 0.05, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .padding(size * 0.035)
                            .shadow(color: color, radius: size * 0.04)
                    }
                    .allowsHitTesting(false)
                }
                // Side of the dome, visible below the cap until it is pressed
                Circle()
                    .fill(color)
                    .brightness(-0.32)
                    .padding(size * 0.10)
                    .offset(y: travel)
                // Cap
                Circle()
                    .fill(RadialGradient(colors: [color.opacity(1), color], center: .init(x: 0.38, y: 0.30), startRadius: 0, endRadius: size * 0.55))
                    .overlay(
                        Circle().fill(RadialGradient(colors: [.white.opacity(lit ? 0.75 : 0.55), .white.opacity(0)],
                                                     center: .init(x: 0.36, y: 0.26), startRadius: 0, endRadius: size * 0.30))
                    )
                    .overlay(
                        Circle().fill(LinearGradient(colors: [.clear, .black.opacity(0.28)], startPoint: .center, endPoint: .bottom))
                    )
                    .overlay(Circle().strokeBorder(.black.opacity(0.18), lineWidth: 1))
                    .brightness(pressed ? -0.14 : (lit ? 0.12 : 0))
                    .padding(size * 0.10)
                    .scaleEffect(pressed ? 0.955 : 1)
                    .offset(y: pressed ? travel : -travel * 0.35)
            }
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// The colour swatches used when editing a button.
struct ColorPalettePicker: View {
    @Binding var selection: String

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
            ForEach(Palette.colors, id: \.hex) { item in
                Button {
                    selection = item.hex
                } label: {
                    Circle()
                        .fill(Color(hex: item.hex))
                        .overlay(Circle().strokeBorder(.primary.opacity(0.25), lineWidth: 1))
                        .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: selection.uppercased() == item.hex ? 3 : 0).padding(-4))
                        .frame(height: 40)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.name)
            }
        }
        .padding(.vertical, 6)
    }
}

extension View {
    /// Small inline title on iPhone; nothing elsewhere.
    func inlineTitle() -> some View {
        #if os(iOS)
        return self.navigationBarTitleDisplayMode(.inline)
        #else
        return self
        #endif
    }

    /// For a sheet whose Save, Cancel or Done is in its navigation bar. From iOS 27 a bar can
    /// minimise as the content scrolls, and on a short display (an iPhone Duo's cover) it does,
    /// taking the sheet's way out with it. This keeps the bar in place.
    @ViewBuilder
    func keepsNavigationBar() -> some View {
        #if os(iOS)
        if #available(iOS 27.0, *) {
            toolbarMinimizationBehavior(.never, for: .navigationBar)
        } else {
            self
        }
        #else
        self
        #endif
    }
}
