import SwiftUI
import CoreText

/// The look: one orange accent, Syne for the big sentences, Geist for everything else,
/// Geist Mono for times. Dark by default, light as an option.
enum Fonts {
    private static var done = false
    /// Fonts ship inside the app (and the lock-screen extension); register them once.
    static func register() {
        guard !done else { return }
        done = true
        for name in ["Syne-ExtraBold", "Syne-Bold", "Geist-Regular", "Geist-Medium", "Geist-SemiBold", "GeistMono-Medium", "GeistMono-SemiBold"] {
            let bundles = [Bundle.main] + Bundle.allBundles
            for b in bundles {
                if let url = b.url(forResource: name, withExtension: "ttf") ?? b.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts") {
                    CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
                    break
                }
            }
        }
    }
}

extension Font {
    /// Big sentence ("Leave in 2:58.")
    static func syne(_ size: CGFloat, bold: Bool = false) -> Font {
        .custom(bold ? "Syne-Bold" : "Syne-ExtraBold", size: size)
    }
    static func geist(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        switch weight {
        case .semibold, .bold, .heavy, .black: return .custom("Geist-SemiBold", size: size)
        case .medium: return .custom("Geist-Medium", size: size)
        default: return .custom("Geist-Regular", size: size)
        }
    }
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .custom(weight == .semibold || weight == .bold ? "GeistMono-SemiBold" : "GeistMono-Medium", size: size)
    }
}

struct Palette {
    let bg, ink, sub, faint, line, track, sheet, future: Color
    static let accent = Color(red: 1, green: 90 / 255, blue: 31 / 255)      // #FF5A1F
    static let good = Color(red: 0.36, green: 0.82, blue: 0.5)
    static let dark = Palette(bg: Color(hex: 0x0E0E10), ink: Color(hex: 0xF4F4F5), sub: Color(hex: 0xA8A8AD),
                              faint: Color(hex: 0x7E7E84), line: Color(hex: 0x232326), track: Color(hex: 0x1E1E21),
                              sheet: Color(hex: 0x18181B), future: Color(hex: 0x3A3A3F))
    static let light = Palette(bg: .white, ink: Color(hex: 0x111111), sub: Color(hex: 0x5E5E62),
                               faint: Color(hex: 0x8A8A8E), line: Color(hex: 0xECECEE), track: Color(hex: 0xECECEE),
                               sheet: .white, future: Color(hex: 0xD4D4D8))
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

private struct PaletteKey: EnvironmentKey { static let defaultValue = Palette.dark }
extension EnvironmentValues {
    var pal: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}
