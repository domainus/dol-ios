import Foundation
import SwiftUI
import UIKit

@MainActor
final class DisplaySettings: ObservableObject {
    private enum Keys {
        static let autoScale = "dol.display.autoScale"
        static let customScale = "dol.display.customScale"
        static let iPadReadingLayout = "dol.display.iPadReadingLayout"
        static let keepScreenAwake = "dol.display.keepScreenAwake"
        static let autoShareExports = "dol.display.autoShareExports"
        static let twoFingerSidebarGesture = "dol.display.twoFingerSidebarGesture"
        static let numberKeyChoices = "dol.display.numberKeyChoices"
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
            return 1.16 // Large iPad Pro / Stage Manager landscape
        } else if viewportWidth >= 740 {
            return 1.08 // iPad portrait / iPad mini landscape / Split View wide
        } else if viewportWidth <= 375 {
            return 0.94 // Compact iPhone SE / mini
        }
        return 1.0
    }
}
