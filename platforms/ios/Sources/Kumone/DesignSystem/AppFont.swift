#if os(iOS)
import CoreText
import SwiftUI
import UIKit

/// Bundled display font: 方正行楷 FZXingKai-S04 (FZXingKai-S04.ttf).
///
/// The font file ships as a KumoneCore package resource and is registered
/// with Core Text on first use, so no Info.plist `UIAppFonts` entry is
/// needed. It is a *display* font only — large titles in the swipe feed and
/// category cards. Body text, controls and every other surface keep the
/// system font, per the Apple Music-style typography standard.
///
/// The PostScript name inside the file is `FZXKK--GBK1-0`, which differs
/// from the family name. Both are probed so a registration that only exposes
/// one of them still resolves.
enum AppFont {
    static let xingKaiFamily = "FZXingKai-S04"
    private static let xingKaiPostScript = "FZXKK--GBK1-0"
    private static var registered = false

    static func registerIfNeeded() {
        guard !registered else { return }
        registered = true
        guard let url = Bundle.module.url(forResource: "FZXingKai-S04", withExtension: "ttf") else {
            return
        }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }

    /// Whether the bundled font is actually usable after registration.
    /// `Font.custom` falls back silently, so callers that need to know
    /// (tests, diagnostics) use this instead of guessing from rendering.
    static var isXingKaiAvailable: Bool {
        registerIfNeeded()
        return UIFont(name: xingKaiPostScript, size: 16) != nil
            || UIFont(name: xingKaiFamily, size: 16) != nil
    }

    /// Display font for large titles. Falls back to semibold system text
    /// when the bundled font is missing, so a bad bundle never blanks a title.
    static func xingKai(size: CGFloat) -> Font {
        registerIfNeeded()
        if UIFont(name: xingKaiPostScript, size: size) != nil
            || UIFont(name: xingKaiFamily, size: size) != nil {
            return Font.custom(xingKaiFamily, size: size)
        }
        return Font.system(size: size, weight: .semibold)
    }
}
#endif
