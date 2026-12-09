import SwiftUI

/// Renders soft real-time ambient glow behind letterbox regions (inspired by DouDuo / GuoDuo).
public struct AmbientLightView: View {
    public let color: Color
    public let level: AmbientLightLevel

    public init(color: Color, level: AmbientLightLevel) {
        self.color = color
        self.level = level
    }

    public var body: some View {
        ZStack {
            Color.black
            if level != .off {
                RadialGradient(
                    colors: [
                        color.opacity(level.opacity),
                        color.opacity(level.opacity * 0.45),
                        Color.black
                    ],
                    center: .center,
                    startRadius: 20,
                    endRadius: 420
                )
                .blur(radius: 44)
                .animation(.easeInOut(duration: 0.75), value: color)
            }
        }
    }
}
