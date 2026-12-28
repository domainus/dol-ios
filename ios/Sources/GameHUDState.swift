import Foundation
import SwiftUI
#if os(macOS)
import AppKit
typealias PortraitImage = NSImage
#else
import UIKit
typealias PortraitImage = UIImage
#endif

struct HUDStatItem: Identifiable, Codable, Equatable {
    let key: String
    let label: String
    let value: Double
    let maxValue: Double
    let invertSeverity: Bool // true for Control (higher is better)

    var id: String { key }

    var fraction: Double {
        guard maxValue > 0 else { return 0 }
        return min(max(value / maxValue, 0), 1)
    }

    var tintColor: Color {
        let ratio = invertSeverity ? (1.0 - fraction) : fraction
        switch key {
        case "arousal":
            return ratio > 0.7 ? .pink : .purple
        case "allure":
            if ratio < 0.35 { return .cyan }
            if ratio < 0.7 { return .purple }
            return .pink
        case "drunk":
            return .orange
        case "drugged":
            return .pink
        case "hallucinogen":
            return .indigo
        case "control":
            if fraction >= 0.6 { return .green }
            if fraction >= 0.3 { return .yellow }
            return .red
        default:
            if ratio < 0.35 { return .teal }
            if ratio < 0.65 { return .orange }
            return .red
        }
    }
}

struct WornClothingItem: Identifiable, Codable, Equatable {
    let slot: String
    let label: String
    let name: String
    let integrity: Double // 0.0 ... 1.0
    let wetness: Double   // 0.0 ... 1.0
    let stateLabel: String

    var id: String { slot }

    var integrityColor: Color {
        if integrity >= 0.7 { return .green }
        if integrity >= 0.35 { return .orange }
        return .red
    }
}

struct MirroredDOMButton: Identifiable, Codable, Equatable {
    let id: String
    let label: String
    let normalizedKey: String
    let isMod: Bool
    let isActive: Bool
}

struct RawHUDPayload: Codable {
    let isInGame: Bool
    let isStartScreen: Bool?
    let passageTitle: String
    let location: String
    let timeText: String
    let dateText: String
    let weather: String
    let temperatureText: String?
    let dayState: String?
    let moonState: String
    let isOutside: Bool?
    let inCombat: Bool?
    let bodyTempText: String?
    let bodyTempLevel: String? // "cold" | "cool" | "normal" | "warm" | "hot"
    let combatEffects: [String]?
    let statusLines: [String]?
    let tipText: String?
    let sprayCount: Int?
    let sprayMax: Int?
    let condomCount: Int?
    let canGoBack: Bool?
    let canGoForward: Bool?
    let hasQuickSave: Bool?
    let quickSaveLabel: String?
    let errorCount: Int?
    let moneyPence: Int
    let hasActiveOverlay: Bool
    let stats: [HUDStatItem]
    let buttons: [MirroredDOMButton]
    let portraitDataURL: String?
    let weatherDataURL: String?
    let bannerDataURL: String?
    let wornItems: [WornClothingItem]?
    let characterTraits: [String]?
}

@MainActor
final class GameHUDState: ObservableObject {
    @Published private(set) var isInGame: Bool = false
    @Published private(set) var isStartScreen: Bool = false
    @Published private(set) var passageTitle: String = ""
    @Published private(set) var location: String = ""
    @Published private(set) var timeText: String = ""
    @Published private(set) var dateText: String = ""
    @Published private(set) var weather: String = ""
    @Published private(set) var temperatureText: String = ""
    @Published private(set) var dayState: String = ""
    @Published private(set) var moonState: String = ""
    @Published private(set) var isOutside: Bool = false
    @Published private(set) var inCombat: Bool = false
    @Published private(set) var bodyTempText: String = ""
    @Published private(set) var bodyTempLevel: String = "normal"
    @Published private(set) var combatEffects: [String] = []
    @Published private(set) var statusLines: [String] = []
    @Published private(set) var tipText: String = ""
    @Published private(set) var sprayCount: Int = 0
    @Published private(set) var sprayMax: Int = 0
    @Published private(set) var condomCount: Int = 0
    @Published private(set) var canGoBack: Bool = false
    @Published private(set) var canGoForward: Bool = false
    @Published private(set) var hasQuickSave: Bool = false
    @Published private(set) var quickSaveLabel: String = ""
    @Published private(set) var errorCount: Int = 0
    @Published private(set) var moneyPence: Int = 0
    @Published private(set) var hasActiveOverlay: Bool = false
    @Published private(set) var stats: [HUDStatItem] = []
    @Published private(set) var coreButtons: [MirroredDOMButton] = []
    @Published private(set) var modButtons: [MirroredDOMButton] = []
    @Published private(set) var portraitImage: PortraitImage?
    @Published private(set) var weatherImage: PortraitImage?
    @Published private(set) var bannerImage: PortraitImage?
    @Published private(set) var wornItems: [WornClothingItem] = []
    @Published private(set) var characterTraits: [String] = []
    @Published private(set) var activeChangeBadges: [String] = []
    @Published private(set) var portraitRevision: Int = 0

    var onImmersionEvent: ((ImmersionEvent) -> Void)?

    private var lastPortraitHash: Int = 0
    private var lastWeatherHash: Int = 0
    private var lastBannerHash: Int = 0
    private var imageDecodeGen: Int = 0
    private var lastWornBySlot: [String: WornClothingItem] = [:]
    private var lastTraitsSet: Set<String> = []
    private var changeBadgeClearTask: Task<Void, Never>?
    private var lastStressFrac: Double = 0
    private var lastPainFrac: Double = 0
    private var lastDateText: String = ""
    private var hasReceivedInitialSnapshot: Bool = false

    var formattedMoney: String {
        let pounds = Double(moneyPence) / 100.0
        return String(format: "£%.2f", pounds)
    }

    var weatherSymbol: String {
        let w = weather.lowercased()
        let m = moonState.lowercased()
        let isNight = dayState.lowercased() == "night"
        if m.contains("blood") { return "moon.circle.fill" }
        if w.contains("thunder") || w.contains("storm") { return "cloud.bolt.rain.fill" }
        if w.contains("snow") || w.contains("blizzard") { return "cloud.snow.fill" }
        if w.contains("rain") || w.contains("drizzle") || w.contains("precipitation") { return "cloud.rain.fill" }
        if w.contains("overcast") || w.contains("heavy cloud") { return "cloud.fill" }
        if w.contains("cloud") { return isNight ? "cloud.moon.fill" : "cloud.sun.fill" }
        if w.contains("clear") || w.contains("sun") { return isNight ? "moon.stars.fill" : "sun.max.fill" }
        return isNight ? "moon.stars.fill" : "sun.max.fill"
    }

    var weatherSummary: String {
        [weather, temperatureText].filter { !$0.isEmpty }.joined(separator: " • ")
    }

    var bodyTempColor: Color {
        switch bodyTempLevel {
        case "cold": return .blue
        case "cool": return .cyan
        case "warm": return .orange
        case "hot": return .red
        default: return .green
        }
    }

    var hasQuickInventory: Bool {
        sprayMax > 0 || condomCount > 0
    }

    func update(from jsonData: Data) {
        guard let payload = try? JSONDecoder().decode(RawHUDPayload.self, from: jsonData) else {
            return
        }
        let wasInCombat = inCombat
        let newInCombat = payload.inCombat ?? !(payload.combatEffects ?? []).isEmpty
        let newIsStart = payload.isStartScreen ?? false
        let newLocation = payload.location.isEmpty ? payload.passageTitle : payload.location
        let newTemp = payload.temperatureText ?? ""
        let newDayState = payload.dayState ?? ""
        let newOutside = payload.isOutside ?? false
        let newBodyTempText = payload.bodyTempText ?? ""
        let newBodyTempLevel = payload.bodyTempLevel ?? "normal"
        let newCombatFx = payload.combatEffects ?? []
        let newStatusLines = payload.statusLines ?? []
        let newTip = payload.tipText ?? ""
        let newSpray = payload.sprayCount ?? 0
        let newSprayMax = payload.sprayMax ?? 0
        let newCondoms = payload.condomCount ?? 0
        let newCanBack = payload.canGoBack ?? false
        let newCanForward = payload.canGoForward ?? false
        let newHasQS = payload.hasQuickSave ?? false
        let newQSLabel = payload.quickSaveLabel ?? ""
        let newErrCount = payload.errorCount ?? 0
        let newCoreButtons = payload.buttons.filter { !$0.isMod }
        let newModButtons = payload.buttons.filter { $0.isMod }

        // Only mutate @Published properties when values actually changed to prevent redundant SwiftUI redraws
        if isInGame != payload.isInGame { isInGame = payload.isInGame }
        if isStartScreen != newIsStart { isStartScreen = newIsStart }
        if passageTitle != payload.passageTitle { passageTitle = payload.passageTitle }
        if location != newLocation { location = newLocation }
        if timeText != payload.timeText { timeText = payload.timeText }
        if dateText != payload.dateText { dateText = payload.dateText }
        if weather != payload.weather { weather = payload.weather }
        if temperatureText != newTemp { temperatureText = newTemp }
        if dayState != newDayState { dayState = newDayState }
        if moonState != payload.moonState { moonState = payload.moonState }
        if isOutside != newOutside { isOutside = newOutside }
        if inCombat != newInCombat { inCombat = newInCombat }
        if bodyTempText != newBodyTempText { bodyTempText = newBodyTempText }
        if bodyTempLevel != newBodyTempLevel { bodyTempLevel = newBodyTempLevel }
        if combatEffects != newCombatFx { combatEffects = newCombatFx }
        if statusLines != newStatusLines { statusLines = newStatusLines }
        if tipText != newTip { tipText = newTip }
        if sprayCount != newSpray { sprayCount = newSpray }
        if sprayMax != newSprayMax { sprayMax = newSprayMax }
        if condomCount != newCondoms { condomCount = newCondoms }
        if canGoBack != newCanBack { canGoBack = newCanBack }
        if canGoForward != newCanForward { canGoForward = newCanForward }
        if hasQuickSave != newHasQS { hasQuickSave = newHasQS }
        if quickSaveLabel != newQSLabel { quickSaveLabel = newQSLabel }
        if errorCount != newErrCount { errorCount = newErrCount }
        if moneyPence != payload.moneyPence { moneyPence = payload.moneyPence }
        if hasActiveOverlay != payload.hasActiveOverlay { hasActiveOverlay = payload.hasActiveOverlay }
        if stats != payload.stats { stats = payload.stats }
        if coreButtons != newCoreButtons { coreButtons = newCoreButtons }
        if modButtons != newModButtons { modButtons = newModButtons }

        var portraitUpdated = false
        let currentGen = imageDecodeGen
        if let dataURL = payload.portraitDataURL, !dataURL.isEmpty {
            let h = dataURL.hashValue
            if h != lastPortraitHash {
                let hadPrevious = (lastPortraitHash != 0)
                lastPortraitHash = h
                if hadPrevious {
                    portraitUpdated = true
                }
                Task.detached(priority: .userInitiated) { [weak self] in
                    guard let img = Self.decodeDataURLOffMain(dataURL) else { return }
                    await MainActor.run {
                        guard let self, self.imageDecodeGen == currentGen, self.lastPortraitHash == h else { return }
                        self.portraitImage = img
                        if hadPrevious {
                            self.portraitRevision += 1
                        }
                    }
                }
            }
        }
        if let wURL = payload.weatherDataURL, !wURL.isEmpty {
            let h = wURL.hashValue
            if h != lastWeatherHash {
                lastWeatherHash = h
                Task.detached(priority: .userInitiated) { [weak self] in
                    guard let img = Self.decodeDataURLOffMain(wURL) else { return }
                    await MainActor.run {
                        guard let self, self.imageDecodeGen == currentGen, self.lastWeatherHash == h else { return }
                        self.weatherImage = img
                    }
                }
            }
        }
        if let bURL = payload.bannerDataURL, !bURL.isEmpty {
            let h = bURL.hashValue
            if h != lastBannerHash {
                lastBannerHash = h
                Task.detached(priority: .userInitiated) { [weak self] in
                    guard let img = Self.decodeDataURLOffMain(bURL) else { return }
                    await MainActor.run {
                        guard let self, self.imageDecodeGen == currentGen, self.lastBannerHash == h else { return }
                        self.bannerImage = img
                    }
                }
            }
        }

        let newWorn = payload.wornItems ?? []
        let newTraits = payload.characterTraits ?? []

        if hasReceivedInitialSnapshot && isInGame {
            let diffs = computeCharacterDiffs(newWorn: newWorn, newTraits: newTraits)
            if !diffs.isEmpty {
                showChangeBadges(diffs)
            }
        }

        if wornItems != newWorn { wornItems = newWorn }
        if characterTraits != newTraits { characterTraits = newTraits }
        lastWornBySlot = Dictionary(uniqueKeysWithValues: newWorn.map { ($0.slot, $0) })
        lastTraitsSet = Set(newTraits)

        let stressFrac = stats.first(where: { $0.key == "stress" })?.fraction ?? 0
        let painFrac = stats.first(where: { $0.key == "pain" })?.fraction ?? 0

        if hasReceivedInitialSnapshot && isInGame {
            if !wasInCombat && newInCombat {
                onImmersionEvent?(.enteredCombat)
            } else if (painFrac - lastPainFrac) >= 0.14 || (stressFrac - lastStressFrac) >= 0.16 {
                onImmersionEvent?(.statSpike(severe: painFrac >= 0.6 || stressFrac >= 0.7))
            } else if !lastDateText.isEmpty && !dateText.isEmpty && dateText != lastDateText {
                onImmersionEvent?(.dayChanged)
            } else if portraitUpdated {
                onImmersionEvent?(.portraitChanged)
            }
        }

        hasReceivedInitialSnapshot = hasReceivedInitialSnapshot || isInGame
        lastStressFrac = stressFrac
        lastPainFrac = painFrac
        if !dateText.isEmpty {
            lastDateText = dateText
        }
    }

    /// Fast path for live animated sprite frames (while the portrait is visible) decoded off the main thread.
    func updateAnimatedPortraitFrame(_ dataURL: String) {
        guard !dataURL.isEmpty else { return }
        let h = dataURL.hashValue
        guard h != lastPortraitHash else { return }
        lastPortraitHash = h
        let currentGen = imageDecodeGen
        Task.detached(priority: .userInitiated) { [weak self] in
            guard let img = Self.decodeDataURLOffMain(dataURL) else { return }
            await MainActor.run {
                guard let self, self.imageDecodeGen == currentGen, self.lastPortraitHash == h else { return }
                self.portraitImage = img
            }
        }
    }

    private func computeCharacterDiffs(newWorn: [WornClothingItem], newTraits: [String]) -> [String] {
        var diffs: [String] = []
        let newMap = Dictionary(uniqueKeysWithValues: newWorn.map { ($0.slot, $0) })

        // Clothing changes: newly lost, newly frayed/tattered, or newly soaked
        for (slot, prev) in lastWornBySlot {
            if let cur = newMap[slot] {
                if cur.name == prev.name {
                    if prev.integrity >= 0.35 && cur.integrity < 0.35 {
                        diffs.append("\(cur.label) tattered")
                    } else if prev.integrity >= 0.7 && cur.integrity < 0.7 {
                        diffs.append("\(cur.label) frayed")
                    }
                    if prev.wetness < 0.75 && cur.wetness >= 0.75 {
                        diffs.append("\(cur.label) soaked")
                    }
                } else {
                    diffs.append("Changed \(cur.label.lowercased())")
                }
            } else {
                diffs.append("Removed \(prev.label.lowercased())")
            }
        }
        for (slot, cur) in newMap where lastWornBySlot[slot] == nil {
            diffs.append("Wearing \(cur.name)")
        }

        // Newly gained traits/expressions (e.g. Blushing, Tearing Up, Soaked, Wolf)
        for t in newTraits where !lastTraitsSet.contains(t) {
            diffs.append(t)
        }
        return Array(diffs.prefix(3))
    }

    private func showChangeBadges(_ badges: [String]) {
        activeChangeBadges = badges
        changeBadgeClearTask?.cancel()
        changeBadgeClearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            guard !Task.isCancelled else { return }
            self?.activeChangeBadges = []
        }
    }

    nonisolated private static func decodeDataURLOffMain(_ dataURL: String) -> PortraitImage? {
        guard let comma = dataURL.firstIndex(of: ",") else { return nil }
        let b64 = String(dataURL[dataURL.index(after: comma)...])
        guard let imgData = Data(base64Encoded: b64, options: .ignoreUnknownCharacters) else { return nil }
        return PortraitImage(data: imgData)
    }

    func button(matchingKey key: String) -> MirroredDOMButton? {
        coreButtons.first(where: { $0.normalizedKey == key })
    }

    func reset() {
        isInGame = false
        isStartScreen = false
        hasActiveOverlay = false
        weather = ""
        temperatureText = ""
        dayState = ""
        isOutside = false
        inCombat = false
        bodyTempText = ""
        bodyTempLevel = "normal"
        combatEffects = []
        statusLines = []
        tipText = ""
        sprayCount = 0
        sprayMax = 0
        condomCount = 0
        canGoBack = false
        canGoForward = false
        hasQuickSave = false
        quickSaveLabel = ""
        errorCount = 0
        stats = []
        coreButtons = []
        modButtons = []
        portraitImage = nil
        weatherImage = nil
        bannerImage = nil
        wornItems = []
        characterTraits = []
        activeChangeBadges = []
        portraitRevision = 0
        lastPortraitHash = 0
        lastWeatherHash = 0
        lastBannerHash = 0
        imageDecodeGen += 1
        lastWornBySlot = [:]
        lastTraitsSet = []
        changeBadgeClearTask?.cancel()
        lastStressFrac = 0
        lastPainFrac = 0
        lastDateText = ""
        hasReceivedInitialSnapshot = false
    }
}
