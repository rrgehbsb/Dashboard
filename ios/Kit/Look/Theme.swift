import SwiftUI

/// One look for Tick, Tape and Tank: black, one white in three strengths, and orange only
/// for "now". The same orange as the second hand of the iPhone's own clock.
/// The phone's own font, so the apps feel like part of the phone (and Hebrew looks right).
struct Palette: Equatable {
    let bg: Color
    let ink: Color
    var dim: Color { ink.opacity(0.62) }    // second line
    var faint: Color { ink.opacity(0.46) }  // labels
    var hair: Color { ink.opacity(0.2) }    // small ruler marks, never text
    static let now = Color.orange
    static let dark = Palette(bg: .black, ink: .white)
    static let light = Palette(bg: .white, ink: Color(white: 0.04))
}

private struct PaletteKey: EnvironmentKey { static let defaultValue = Palette.dark }
extension EnvironmentValues {
    var pal: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

enum Look {
    static let side: CGFloat = 24            // left and right edge of every screen
    static let spring = Animation.spring(duration: 0.42, bounce: 0.18)
    static let quick = Animation.spring(duration: 0.26, bounce: 0.1)
    static let sizes = DynamicTypeSize.medium...DynamicTypeSize.accessibility1   // how far the phone's text size may stretch us
}

/// Five sizes, that's all: number, title, lead, body, small. They follow the text size set on the phone
/// (big numbers stay as they are, they're already big).
enum Face { case number(CGFloat), title, lead, body, small }

private struct FaceStyle: ViewModifier {
    let face: Face
    let weight: Font.Weight?
    @ScaledMetric(relativeTo: .body) private var k: CGFloat = 100
    @ScaledMetric(relativeTo: .largeTitle) private var big: CGFloat = 100
    func body(content: Content) -> some View {
        switch face {
        case .number(let s): content.font(.system(size: s, weight: weight ?? .medium).monospacedDigit()).tracking(-s * 0.045)
        case .title: content.font(.system(size: 34 * big / 100, weight: weight ?? .semibold)).tracking(-0.7)
        case .lead: content.font(.system(size: 22 * k / 100, weight: weight ?? .medium)).tracking(-0.25)
        case .body: content.font(.system(size: 17 * k / 100, weight: weight ?? .regular))
        case .small: content.font(.system(size: 15 * k / 100, weight: weight ?? .regular))
        }
    }
}
extension View {
    func face(_ f: Face, _ weight: Font.Weight? = nil) -> some View { modifier(FaceStyle(face: f, weight: weight)) }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
