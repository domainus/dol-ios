import Foundation
import SwiftUI
import UIKit

enum AppleThemeAppearance: String, CaseIterable, Identifiable {
    case dark = "dark"
    case oled = "oled"
    case sepia = "sepia"
    case light = "light"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .dark: return "iOS Dark"
        case .oled: return "OLED Black"
        case .sepia: return "Warm Book"
        case .light: return "iOS Light"
        }
    }

    var preferredColorScheme: ColorScheme {
        self == .light ? .light : .dark
    }

    var backdropColor: Color {
        switch self {
        case .dark: return Color(red: 0.086, green: 0.090, blue: 0.114)
        case .oled: return .black
        case .sepia: return Color(red: 0.125, green: 0.110, blue: 0.094)
        case .light: return Color(red: 0.949, green: 0.949, blue: 0.969)
        }
    }
}

enum AppleReadingFont: String, CaseIterable, Identifiable {
    case system = "system"
    case serif = "serif"
    case rounded = "rounded"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "SF Pro"
        case .serif: return "New York Serif"
        case .rounded: return "SF Rounded"
        }
    }
}

@MainActor
final class DisplaySettings: ObservableObject {
    private enum Keys {
        static let nativeUIEnabled = "dol.display.nativeUIEnabled"
        static let appleThemeEnabled = "dol.display.appleThemeEnabled"
        static let themeAppearance = "dol.display.themeAppearance"
        static let readingFont = "dol.display.readingFont"
        static let tapHapticsEnabled = "dol.display.tapHapticsEnabled"
        static let autoScale = "dol.display.autoScale"
        static let customScale = "dol.display.customScale"
        static let iPadReadingLayout = "dol.display.iPadReadingLayout"
        static let keepScreenAwake = "dol.display.keepScreenAwake"
        static let autoShareExports = "dol.display.autoShareExports"
        static let twoFingerSidebarGesture = "dol.display.twoFingerSidebarGesture"
        static let numberKeyChoices = "dol.display.numberKeyChoices"
    }

    /// Layer 2: Native SwiftUI Top/Bottom HUD (iPhone) and Split Sidebar (iPad) with auto-discovered mod buttons
    @Published var nativeUIEnabled: Bool {
        didSet { UserDefaults.standard.set(nativeUIEnabled, forKey: Keys.nativeUIEnabled) }
    }

    /// Layer 1: Apple HIG CSS visual skin inside WKWebView
    @Published var appleThemeEnabled: Bool {
        didSet { UserDefaults.standard.set(appleThemeEnabled, forKey: Keys.appleThemeEnabled) }
    }

    @Published var themeAppearance: AppleThemeAppearance {
        didSet { UserDefaults.standard.set(themeAppearance.rawValue, forKey: Keys.themeAppearance) }
    }

    @Published var readingFont: AppleReadingFont {
        didSet { UserDefaults.standard.set(readingFont.rawValue, forKey: Keys.readingFont) }
    }

    @Published var tapHapticsEnabled: Bool {
        didSet { UserDefaults.standard.set(tapHapticsEnabled, forKey: Keys.tapHapticsEnabled) }
    }

    @Published var autoScale: Bool {
        didSet { UserDefaults.standard.set(autoScale, forKey: Keys.autoScale) }
    }

    /// Percentage scale (0.85 ... 1.40) used when `autoScale == false`
    @Published var customScale: Double {
        didSet { UserDefaults.standard.set(customScale, forKey: Keys.customScale) }
    }

    /// Keeps passage text at a comfortable reading column width on iPad / wide screens
    @Published var iPadReadingLayout: Bool {
        didSet { UserDefaults.standard.set(iPadReadingLayout, forKey: Keys.iPadReadingLayout) }
    }

    @Published var keepScreenAwake: Bool {
        didSet {
            UserDefaults.standard.set(keepScreenAwake, forKey: Keys.keepScreenAwake)
            UIApplication.shared.isIdleTimerDisabled = keepScreenAwake
        }
    }

    @Published var autoShareExports: Bool {
        didSet { UserDefaults.standard.set(autoShareExports, forKey: Keys.autoShareExports) }
    }

    @Published var twoFingerSidebarGesture: Bool {
        didSet { UserDefaults.standard.set(twoFingerSidebarGesture, forKey: Keys.twoFingerSidebarGesture) }
    }

    @Published var numberKeyChoices: Bool {
        didSet { UserDefaults.standard.set(numberKeyChoices, forKey: Keys.numberKeyChoices) }
    }

    init() {
        let defaults = UserDefaults.standard
        self.nativeUIEnabled = defaults.object(forKey: Keys.nativeUIEnabled) as? Bool ?? true
        self.appleThemeEnabled = defaults.object(forKey: Keys.appleThemeEnabled) as? Bool ?? true
        self.themeAppearance = AppleThemeAppearance(rawValue: defaults.string(forKey: Keys.themeAppearance) ?? "") ?? .dark
        self.readingFont = AppleReadingFont(rawValue: defaults.string(forKey: Keys.readingFont) ?? "") ?? .system
        self.tapHapticsEnabled = defaults.object(forKey: Keys.tapHapticsEnabled) as? Bool ?? true
        self.autoScale = defaults.object(forKey: Keys.autoScale) as? Bool ?? true
        let savedScale = defaults.double(forKey: Keys.customScale)
        self.customScale = savedScale > 0 ? min(max(savedScale, 0.85), 1.40) : 1.0
        self.iPadReadingLayout = defaults.object(forKey: Keys.iPadReadingLayout) as? Bool ?? true
        let awake = defaults.object(forKey: Keys.keepScreenAwake) as? Bool ?? false
        self.keepScreenAwake = awake
        self.autoShareExports = defaults.object(forKey: Keys.autoShareExports) as? Bool ?? false
        self.twoFingerSidebarGesture = defaults.object(forKey: Keys.twoFingerSidebarGesture) as? Bool ?? true
        self.numberKeyChoices = defaults.object(forKey: Keys.numberKeyChoices) as? Bool ?? true
        UIApplication.shared.isIdleTimerDisabled = awake
    }

    /// Computes effective CSS scale factor for a given viewport width (in iOS points).
    func effectiveScale(for viewportWidth: CGFloat) -> Double {
        if !autoScale {
            return customScale
        }
        if viewportWidth >= 1100 {
            return 1.12 // Large iPad Pro / Stage Manager
        } else if viewportWidth >= 740 {
            return 1.06 // iPad portrait / Split View
        } else if viewportWidth <= 375 {
            return 0.94 // Compact iPhone SE / mini
        }
        return 1.0
    }
}
