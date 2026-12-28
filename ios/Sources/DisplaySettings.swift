import Foundation
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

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

#if !os(macOS)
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
        static let ambientAtmosphere = "dol.immersion.ambientAtmosphere"
        static let contextualHaptics = "dol.immersion.contextualHaptics"
        static let ambientSoundscape = "dol.immersion.ambientSoundscape"
        static let ambientSoundscapeVolume = "dol.immersion.ambientSoundscapeVolume"
        static let immersiveReadingMode = "dol.immersion.immersiveReadingMode"
        static let passageTransitions = "dol.immersion.passageTransitions"
        static let miniPortraitInTopBar = "dol.immersion.miniPortraitInTopBar"
        static let floatingCharacterPiP = "dol.immersion.floatingCharacterPiP"
        static let liveAnimatedPortrait = "dol.immersion.liveAnimatedPortrait"
        static let characterChangeAlerts = "dol.immersion.characterChangeAlerts"
        static let scenicBackdrop = "dol.immersion.scenicBackdrop"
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

    // MARK: - Immersion Settings

    @Published var ambientAtmosphereEnabled: Bool {
        didSet { UserDefaults.standard.set(ambientAtmosphereEnabled, forKey: Keys.ambientAtmosphere) }
    }

    @Published var contextualHapticsEnabled: Bool {
        didSet { UserDefaults.standard.set(contextualHapticsEnabled, forKey: Keys.contextualHaptics) }
    }

    @Published var ambientSoundscapeEnabled: Bool {
        didSet { UserDefaults.standard.set(ambientSoundscapeEnabled, forKey: Keys.ambientSoundscape) }
    }

    @Published var ambientSoundscapeVolume: Double {
        didSet { UserDefaults.standard.set(ambientSoundscapeVolume, forKey: Keys.ambientSoundscapeVolume) }
    }

    @Published var immersiveReadingMode: Bool {
        didSet { UserDefaults.standard.set(immersiveReadingMode, forKey: Keys.immersiveReadingMode) }
    }

    @Published var passageTransitionsEnabled: Bool {
        didSet { UserDefaults.standard.set(passageTransitionsEnabled, forKey: Keys.passageTransitions) }
    }

    @Published var miniPortraitInTopBar: Bool {
        didSet { UserDefaults.standard.set(miniPortraitInTopBar, forKey: Keys.miniPortraitInTopBar) }
    }

    @Published var floatingCharacterPiPEnabled: Bool {
        didSet { UserDefaults.standard.set(floatingCharacterPiPEnabled, forKey: Keys.floatingCharacterPiP) }
    }

    @Published var liveAnimatedPortraitEnabled: Bool {
        didSet { UserDefaults.standard.set(liveAnimatedPortraitEnabled, forKey: Keys.liveAnimatedPortrait) }
    }

    @Published var characterChangeAlertsEnabled: Bool {
        didSet { UserDefaults.standard.set(characterChangeAlertsEnabled, forKey: Keys.characterChangeAlerts) }
    }

    @Published var scenicBackdropEnabled: Bool {
        didSet { UserDefaults.standard.set(scenicBackdropEnabled, forKey: Keys.scenicBackdrop) }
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
        self.ambientAtmosphereEnabled = defaults.object(forKey: Keys.ambientAtmosphere) as? Bool ?? true
        self.contextualHapticsEnabled = defaults.object(forKey: Keys.contextualHaptics) as? Bool ?? true
        self.ambientSoundscapeEnabled = defaults.object(forKey: Keys.ambientSoundscape) as? Bool ?? false
        let savedVol = defaults.object(forKey: Keys.ambientSoundscapeVolume) as? Double ?? 0.45
        self.ambientSoundscapeVolume = min(max(savedVol, 0.1), 1.0)
        self.immersiveReadingMode = defaults.object(forKey: Keys.immersiveReadingMode) as? Bool ?? true
        self.passageTransitionsEnabled = defaults.object(forKey: Keys.passageTransitions) as? Bool ?? true
        self.miniPortraitInTopBar = defaults.object(forKey: Keys.miniPortraitInTopBar) as? Bool ?? true
        self.floatingCharacterPiPEnabled = defaults.object(forKey: Keys.floatingCharacterPiP) as? Bool ?? false
        self.liveAnimatedPortraitEnabled = defaults.object(forKey: Keys.liveAnimatedPortrait) as? Bool ?? true
        self.characterChangeAlertsEnabled = defaults.object(forKey: Keys.characterChangeAlerts) as? Bool ?? true
        self.scenicBackdropEnabled = defaults.object(forKey: Keys.scenicBackdrop) as? Bool ?? true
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

#endif
