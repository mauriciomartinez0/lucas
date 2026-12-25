import SwiftUI

/// Slow mesh of cream, lavender, coral and deep violet. White text is readable on its middle.
struct VoiceBackground: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate.remainder(dividingBy: 3_600)
            if #available(iOS 18, *) {
                mesh(time: time)
            } else {
                circles(time: time)
            }
        }
        .overlay {
            // Large text reaches the light colors at the top.
            if dynamicTypeSize.isAccessibilitySize || contrast == .increased { Color.black.opacity(0.45) }
        }
        .overlay {
            // Keeps large white text at 4.5:1, and the prompt above 3:1, at any moment of the animation.
            RadialGradient(
                colors: [.black.opacity(0.22), .black.opacity(0.18), .clear],
                center: .center, startRadius: 0, endRadius: 360
            )
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    @available(iOS 18, *)
    private func mesh(time: Double) -> some View {
        let a = Float(sin(time * 0.45)), b = Float(cos(time * 0.35)), c = Float(sin(time * 0.3 + 1.7))
        return MeshGradient(
            width: 3,
            height: 4,
            points: [
                [0, 0], [0.5 + 0.12 * a, 0], [1, 0],
                [0, 0.24 + 0.04 * b], [0.5 + 0.14 * b, 0.24 + 0.05 * a], [1, 0.26 + 0.05 * c],
                [0, 0.52 + 0.04 * c], [0.5 + 0.14 * c, 0.52 + 0.05 * b], [1, 0.52 + 0.05 * a],
                [0, 1], [0.5 + 0.12 * b, 1], [1, 1],
            ],
            colors: [
                Color(hex: 0xE8D3AC), Color(hex: 0xDDB7A6), Color(hex: 0xB5B6E2),
                Color(hex: 0xD9805F), Color(hex: 0xC26A6E), Color(hex: 0x7F7BB8),
                Color(hex: 0xC4473F), Color(hex: 0xB93A37), Color(hex: 0x6B3F66),
                Color(hex: 0xC9706F), Color(hex: 0xB23F41), Color(hex: 0x472B52),
            ]
        )
    }

    private func circles(time: Double) -> some View {
        GeometryReader { proxy in
            let width = proxy.size.width, height = proxy.size.height
            let a = sin(time * 0.45) * 0.06, b = cos(time * 0.35) * 0.06
            ZStack {
                Color(hex: 0xB93A37)
                Circle().fill(Color(hex: 0xE8D3AC))
                    .frame(width: width * 1.1)
                    .position(x: width * (0.05 + a), y: height * 0.02)
                Circle().fill(Color(hex: 0x9C98CF))
                    .frame(width: width * 1.2)
                    .position(x: width * (1 + b), y: height * (0.1 + a))
                Circle().fill(Color(hex: 0x472B52))
                    .frame(width: width * 1.1)
                    .position(x: width * (1.1 + a), y: height * (0.8 + b))
                Circle().fill(Color(hex: 0xC9706F))
                    .frame(width: width * 0.7)
                    .position(x: width * 0.05, y: height * (1 + a))
            }
            .blur(radius: 80)
        }
    }
}
