import AppKit
import SwiftUI

/// The look: every colour, size and font by name. Now "Soft cartoon". To change the look, change this file only.
public enum Theme {
    static let ink = Color(hex: 0x2B2A28)
    static let soft = Color(hex: 0x66615A)
    static let panel = Color(hex: 0xFFFFFF)
    static let line: CGFloat = 1.5
    /// A hard edge below the panel, not a blur.
    public static let shadow: CGFloat = 3
    public static let railWidth: CGFloat = 320
    /// Tucked, as much of the pill stays on screen as it is high: its round end.
    public static let pillHeight: CGFloat = 48
    static let stackWidth: CGFloat = 246
    /// Find stays a small thing to glance at, however much it lists.
    static let findHeight: CGFloat = 560
    /// Settings lines need more room than titles.
    static let connectWidth: CGFloat = 420
    static let panelCorner: CGFloat = 20
    static let pillCorner: CGFloat = 24
    static let panelPadding: CGFloat = 6
    static let rowCorner: CGFloat = 10
    /// The least height of anything to press.
    static let target: CGFloat = 44

    static let card = Color(hex: 0xFFE9A8)
    static let cardLabel = Color(hex: 0x7A4B00)
    static let cardSoft = Color(hex: 0x5C5446)
    static let cardCorner: CGFloat = 14
    static let buttonCorner: CGFloat = 12
    /// Under what finished work came back with: the green of its mark, paler, and a green that reads on it.
    static let result = Color(hex: 0xE1F3DA)
    static let resultLabel = Color(hex: 0x2F6B2A)

    static let focus = Color(hex: 0x1769C2)
    /// The button that folds the rail away: the yellow of a Mac window's.
    static let collapse = Color(hex: 0xFFCF4A)

    static let markLine: CGFloat = 1.6
    static let working = Color(hex: 0xBDE3F2)
    static let needsYou = Color(hex: 0xFFAE57)
    static let done = Color(hex: 0xBFE5B5)
    static let stopped = Color(hex: 0xF7B5AA)
    static let quietLine = Color(hex: 0x8A857C)
    /// The badge when nothing runs.
    static let off = Color(hex: 0xCFC9BF)

    static let heading = font(22, .semibold)
    static let wordmark = font(18, .semibold)
    static let question = font(16, .semibold)
    static let title = font(14, .medium)
    static let button = font(14, .semibold)
    static let small = font(13)
    static let label = font(13, .semibold)
    static let tiny = font(12, .semibold)
    static let code = Font.system(size: 11, design: .monospaced)

    static func box(_ corner: CGFloat) -> RoundedRectangle { RoundedRectangle(cornerRadius: corner, style: .circular) }

    private static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let face = switch weight {
        case .medium: "Medium"
        case .semibold: "SemiBold"
        case .bold: "Bold"
        default: "Regular"
        }
        return .custom("Fredoka-\(face)", fixedSize: size)
    }

    /// Call once, before the first view.
    public static func loadFonts() {
        // `Bundle.module` does not look inside an app's Resources, so look there first.
        let url = Bundle.main.url(forResource: "Fredoka", withExtension: "woff2") ?? Bundle.module.url(forResource: "Fredoka", withExtension: "woff2")
        if let url { CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
