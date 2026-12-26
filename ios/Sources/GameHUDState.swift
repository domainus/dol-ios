import Foundation
import SwiftUI
import UIKit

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
        if key == "arousal" {
            return ratio > 0.7 ? .pink : .purple
        }
        if key == "control" {
            if fraction >= 0.6 { return .green }
            if fraction >= 0.3 { return .yellow }
            return .red
        }
        if ratio < 0.35 { return .teal }
        if ratio < 0.65 { return .orange }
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
    let passageTitle: String
    let location: String
    let timeText: String
    let dateText: String
    let weather: String
    let moonState: String
    let moneyPence: Int
    let hasActiveOverlay: Bool
    let stats: [HUDStatItem]
    let buttons: [MirroredDOMButton]
    let portraitDataURL: String?
}

@MainActor
final class GameHUDState: ObservableObject {
    @Published private(set) var isInGame: Bool = false
    @Published private(set) var passageTitle: String = ""
    @Published private(set) var location: String = ""
    @Published private(set) var timeText: String = ""
    @Published private(set) var dateText: String = ""
    @Published private(set) var weather: String = ""
    @Published private(set) var moonState: String = ""
    @Published private(set) var moneyPence: Int = 0
    @Published private(set) var hasActiveOverlay: Bool = false
    @Published private(set) var stats: [HUDStatItem] = []
    @Published private(set) var coreButtons: [MirroredDOMButton] = []
    @Published private(set) var modButtons: [MirroredDOMButton] = []
    @Published private(set) var portraitImage: UIImage?

    private var lastPortraitHash: Int = 0

    var formattedMoney: String {
        let pounds = Double(moneyPence) / 100.0
        return String(format: "£%.2f", pounds)
    }

    var weatherSymbol: String {
        let w = weather.lowercased()
        let m = moonState.lowercased()
        if m.contains("blood") { return "moon.circle.fill" }
        if w.contains("rain") || w.contains("drizzle") { return "cloud.rain.fill" }
        if w.contains("snow") || w.contains("blizzard") { return "cloud.snow.fill" }
        if w.contains("overcast") || w.contains("cloud") { return "cloud.fill" }
        if w.contains("clear") || w.contains("sun") { return "sun.max.fill" }
        return "sparkles"
    }

    func update(from jsonData: Data) {
        guard let payload = try? JSONDecoder().decode(RawHUDPayload.self, from: jsonData) else {
            return
        }
        isInGame = payload.isInGame
        passageTitle = payload.passageTitle
        location = payload.location.isEmpty ? payload.passageTitle : payload.location
        timeText = payload.timeText
        dateText = payload.dateText
        weather = payload.weather
        moonState = payload.moonState
        moneyPence = payload.moneyPence
        hasActiveOverlay = payload.hasActiveOverlay
        stats = payload.stats
        coreButtons = payload.buttons.filter { !$0.isMod }
        modButtons = payload.buttons.filter { $0.isMod }

        if let dataURL = payload.portraitDataURL, !dataURL.isEmpty {
            let h = dataURL.hashValue
            if h != lastPortraitHash {
                lastPortraitHash = h
                if let comma = dataURL.firstIndex(of: ",") {
                    let b64 = String(dataURL[dataURL.index(after: comma)...])
                    if let imgData = Data(base64Encoded: b64, options: .ignoreUnknownCharacters),
                       let uiImg = UIImage(data: imgData) {
                        portraitImage = uiImg
                    }
                }
            }
        }
    }

    func button(matchingKey key: String) -> MirroredDOMButton? {
        coreButtons.first(where: { $0.normalizedKey == key })
    }

    func reset() {
        isInGame = false
        hasActiveOverlay = false
        stats = []
        coreButtons = []
        modButtons = []
        portraitImage = nil
        lastPortraitHash = 0
    }
}
