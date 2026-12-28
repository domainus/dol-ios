import AVFoundation
import CoreAudio
import CoreHaptics
import Foundation
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// MARK: - Immersion Events

enum ImmersionEvent {
    case enteredCombat
    case statSpike(severe: Bool)
    case portraitChanged
    case dayChanged
    case quickSaved
}

#if !os(macOS)
// MARK: - Contextual Core Haptics Engine

@MainActor
final class ContextualHapticsEngine {
    static let shared = ContextualHapticsEngine()

    private var engine: CHHapticEngine?
    private let supportsHaptics: Bool
    private var lastEventAt: Date = .distantPast

    private init() {
        self.supportsHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics
        prepareEngine()
    }

    func prepareEngine() {
        guard supportsHaptics else { return }
        if engine == nil {
            do {
                let eng = try CHHapticEngine()
                eng.isAutoShutdownEnabled = true
                eng.resetHandler = { [weak self] in
                    Task { @MainActor in
                        try? self?.engine?.start()
                    }
                }
                engine = eng
            } catch {
                engine = nil
            }
        }
        try? engine?.start()
    }

    func handle(_ event: ImmersionEvent, enabled: Bool) {
        guard enabled else { return }
        let now = Date()
        // Prevent rapid overlapping pulses during fast passage clicks
        if now.timeIntervalSince(lastEventAt) < 0.25 {
            return
        }
        lastEventAt = now

        switch event {
        case .enteredCombat:
            playHeartbeat(intensity: 0.78)
        case .statSpike(let severe):
            playStatSpike(severe: severe)
        case .portraitChanged:
            playSoftShimmer()
        case .dayChanged:
            playDayChimeTap()
        case .quickSaved:
            playSaveConfirm()
        }
    }

    func playChoiceTap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    func playHeartbeat(intensity: Float = 0.72) {
        guard supportsHaptics else {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            return
        }
        prepareEngine()
        let clamped = min(max(intensity, 0.25), 1.0)
        let events: [CHHapticEvent] = [
            CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: clamped),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.22),
                ],
                relativeTime: 0.0
            ),
            CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: clamped * 0.65),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.18),
                ],
                relativeTime: 0.17
            ),
        ]
        play(events: events)
    }

    private func playStatSpike(severe: Bool) {
        guard supportsHaptics else {
            UINotificationFeedbackGenerator().notificationOccurred(severe ? .warning : .error)
            return
        }
        prepareEngine()
        let peak: Float = severe ? 0.85 : 0.55
        let events: [CHHapticEvent] = [
            CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: peak),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.55),
                ],
                relativeTime: 0.0
            ),
            CHHapticEvent(
                eventType: .hapticContinuous,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: peak * 0.45),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.25),
                ],
                relativeTime: 0.06,
                duration: 0.14
            ),
        ]
        play(events: events)
    }

    private func playSoftShimmer() {
        guard supportsHaptics else {
            UISelectionFeedbackGenerator().selectionChanged()
            return
        }
        prepareEngine()
        let events = [
            CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.35),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.72),
                ],
                relativeTime: 0.0
            )
        ]
        play(events: events)
    }

    private func playDayChimeTap() {
        guard supportsHaptics else {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            return
        }
        prepareEngine()
        let events = [
            CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.45),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5),
                ],
                relativeTime: 0.0
            ),
            CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.62),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.7),
                ],
                relativeTime: 0.11
            ),
        ]
        play(events: events)
    }

    private func playSaveConfirm() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    private func play(events: [CHHapticEvent]) {
        guard let engine else { return }
        do {
            let pattern = try CHHapticPattern(events: events, parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: 0)
        } catch {
            // Silent fallback if engine is temporarily suspended
        }
    }
}

#endif

// MARK: - Procedural Ambient Soundscape Engine (Zero Audio Assets, Mixes with Music)

private final class SoundscapeDSPState: @unchecked Sendable {
    private let lock = NSLock()

    // Target mix levels updated from MainActor based on live game state
    var targetMaster: Float = 0.0
    var targetRain: Float = 0.0
    var targetRainMuffle: Float = 0.25 // 0 = crisp outdoor, 1 = muffled behind glass
    var targetWind: Float = 0.0
    var targetOcean: Float = 0.0
    var targetNight: Float = 0.0
    var targetRoom: Float = 0.0
    var targetHeartbeat: Float = 0.0

    // Smoothed DSP parameters (audio thread only)
    var curMaster: Float = 0.0
    var curRain: Float = 0.0
    var curMuffle: Float = 0.25
    var curWind: Float = 0.0
    var curOcean: Float = 0.0
    var curNight: Float = 0.0
    var curRoom: Float = 0.0
    var curHeartbeat: Float = 0.0

    // PRNG & filter state (audio thread only)
    var rngL: UInt32 = 0x12345678
    var rngR: UInt32 = 0x9E3779B9
    var pinkL0: Float = 0, pinkL1: Float = 0, pinkL2: Float = 0
    var pinkR0: Float = 0, pinkR1: Float = 0, pinkR2: Float = 0
    var lpRainL: Float = 0, lpRainR: Float = 0
    var lpWindL: Float = 0, lpWindR: Float = 0
    var lpOceanL: Float = 0, lpOceanR: Float = 0
    var phaseOcean: Float = 0
    var phaseWind: Float = 0
    var phaseCricket: Float = 0
    var phaseCricketEnv: Float = 0
    var phaseHeart: Float = 0
    var sampleCount: UInt64 = 0

    func updateTargets(
        master: Float,
        rain: Float,
        muffle: Float,
        wind: Float,
        ocean: Float,
        night: Float,
        room: Float,
        heartbeat: Float
    ) {
        lock.lock()
        targetMaster = master
        targetRain = rain
        targetRainMuffle = muffle
        targetWind = wind
        targetOcean = ocean
        targetNight = night
        targetRoom = room
        targetHeartbeat = heartbeat
        lock.unlock()
    }

    func snapshotTargets() -> (Float, Float, Float, Float, Float, Float, Float, Float) {
        lock.lock()
        let t = (targetMaster, targetRain, targetRainMuffle, targetWind, targetOcean, targetNight, targetRoom, targetHeartbeat)
        lock.unlock()
        return t
    }
}

@MainActor
final class AmbientSoundscapeEngine: ObservableObject {
    static let shared = AmbientSoundscapeEngine()

    private let dsp = SoundscapeDSPState()
    private var audioEngine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?
    private var isEngineRunning = false
    private var isEnabled = false
    private var isForeground = true

    private init() {}

    func configure(enabled: Bool, volume: Double, hud: GameHUDState) {
        isEnabled = enabled
        updateMix(enabled: enabled && isForeground, volume: volume, hud: hud)

        if enabled && isForeground {
            startIfNeeded()
        } else if !enabled {
            stop()
        }
    }

    func setForeground(_ active: Bool, enabled: Bool, volume: Double, hud: GameHUDState) {
        isForeground = active
        if active && enabled {
            startIfNeeded()
            updateMix(enabled: true, volume: volume, hud: hud)
        } else {
            dsp.updateTargets(master: 0, rain: 0, muffle: 0.5, wind: 0, ocean: 0, night: 0, room: 0, heartbeat: 0)
            stop()
        }
    }

    private func updateMix(enabled: Bool, volume: Double, hud: GameHUDState) {
        guard enabled, hud.isInGame else {
            dsp.updateTargets(master: 0, rain: 0, muffle: 0.5, wind: 0, ocean: 0, night: 0, room: 0, heartbeat: 0)
            return
        }

        let w = hud.weather.lowercased()
        let loc = hud.location.lowercased()
        let isNight = hud.dayState.lowercased() == "night"
        let isOutside = hud.isOutside

        let isHeavyRain = w.contains("heavy rain") || w.contains("thunder") || w.contains("storm")
        let isLightRain = w.contains("rain") || w.contains("drizzle")
        let isSnow = w.contains("snow") || w.contains("blizzard")
        let isBeach = loc.contains("beach") || loc.contains("sea") || loc.contains("ocean") || loc.contains("dock") || loc.contains("coast") || loc.contains("cliff")

        var rain: Float = 0.0
        if isHeavyRain { rain = 0.9 }
        else if isLightRain { rain = 0.55 }

        let muffle: Float = isOutside ? 0.12 : 0.78
        var wind: Float = isOutside ? 0.25 : 0.06
        if isSnow { wind = isOutside ? 0.65 : 0.2 }
        else if isHeavyRain { wind = isOutside ? 0.5 : 0.18 }

        let ocean: Float = isBeach ? (isOutside ? 0.75 : 0.30) : 0.0
        let night: Float = (isNight && isOutside && !isHeavyRain && !isSnow) ? 0.38 : 0.0
        let room: Float = isOutside ? 0.04 : 0.22

        let stressFrac = hud.stats.first(where: { $0.key == "stress" })?.fraction ?? 0
        let painFrac = hud.stats.first(where: { $0.key == "pain" })?.fraction ?? 0
        var heartbeat: Float = 0.0
        if hud.inCombat {
            heartbeat = 0.55
        } else if stressFrac > 0.72 || painFrac > 0.70 {
            heartbeat = Float(max(stressFrac, painFrac) - 0.65) * 1.1
        }

        let master = Float(min(max(volume, 0.05), 1.0)) * 0.28
        dsp.updateTargets(
            master: master,
            rain: rain,
            muffle: muffle,
            wind: wind,
            ocean: ocean,
            night: night,
            room: room,
            heartbeat: min(heartbeat, 0.65)
        )
    }

    private func startIfNeeded() {
        guard !isEngineRunning else { return }
        do {
            // Respect iPhone silent switch and mix gracefully with user's music/podcasts
            #if !os(macOS)
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            #endif

            let engine = AVAudioEngine()
            let sampleRate: Double = 44100
            guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else { return }

            let state = dsp
            let invSR = Float(1.0 / sampleRate)
            let twoPi: Float = .pi * 2.0

            let node = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
                let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
                guard abl.count >= 2,
                      let outL = abl[0].mData?.assumingMemoryBound(to: Float.self),
                      let outR = abl[1].mData?.assumingMemoryBound(to: Float.self) else {
                    return noErr
                }

                let (tMaster, tRain, tMuffle, tWind, tOcean, tNight, tRoom, tHeart) = state.snapshotTargets()
                let smooth: Float = 0.00025

                for i in 0..<Int(frameCount) {
                    state.curMaster += (tMaster - state.curMaster) * smooth
                    state.curRain += (tRain - state.curRain) * smooth
                    state.curMuffle += (tMuffle - state.curMuffle) * smooth
                    state.curWind += (tWind - state.curWind) * smooth
                    state.curOcean += (tOcean - state.curOcean) * smooth
                    state.curNight += (tNight - state.curNight) * smooth
                    state.curRoom += (tRoom - state.curRoom) * smooth
                    state.curHeartbeat += (tHeart - state.curHeartbeat) * smooth

                    // Fast xorshift32 stereo white noise [-1, 1]
                    state.rngL ^= state.rngL &<< 13
                    state.rngL ^= state.rngL &>> 17
                    state.rngL ^= state.rngL &<< 5
                    let wL = (Float(Int32(bitPattern: state.rngL)) / Float(Int32.max))

                    state.rngR ^= state.rngR &<< 13
                    state.rngR ^= state.rngR &>> 17
                    state.rngR ^= state.rngR &<< 5
                    let wR = (Float(Int32(bitPattern: state.rngR)) / Float(Int32.max))

                    // 3-pole pink noise approximation (warm natural spectrum)
                    state.pinkL0 = 0.997 * state.pinkL0 + wL * 0.029
                    state.pinkL1 = 0.985 * state.pinkL1 + wL * 0.032
                    state.pinkL2 = 0.950 * state.pinkL2 + wL * 0.048
                    let pinkL = state.pinkL0 + state.pinkL1 + state.pinkL2 + wL * 0.018

                    state.pinkR0 = 0.997 * state.pinkR0 + wR * 0.029
                    state.pinkR1 = 0.985 * state.pinkR1 + wR * 0.032
                    state.pinkR2 = 0.950 * state.pinkR2 + wR * 0.048
                    let pinkR = state.pinkR0 + state.pinkR1 + state.pinkR2 + wR * 0.018

                    // Rain: outdoor bright vs indoor muffled low-pass
                    let rainAlpha = 0.06 + (1.0 - state.curMuffle) * 0.42
                    state.lpRainL += (pinkL - state.lpRainL) * rainAlpha
                    state.lpRainR += (pinkR - state.lpRainR) * rainAlpha
                    let rainL = state.lpRainL * state.curRain
                    let rainR = state.lpRainR * state.curRain

                    // Wind: slow-drifting low-passed swell
                    state.phaseWind += twoPi * 0.09 * invSR
                    if state.phaseWind > twoPi { state.phaseWind -= twoPi }
                    let windMod = 0.55 + 0.45 * sinf(state.phaseWind)
                    state.lpWindL += (pinkL - state.lpWindL) * 0.035
                    state.lpWindR += (pinkR - state.lpWindR) * 0.035
                    let windL = state.lpWindL * state.curWind * windMod
                    let windR = state.lpWindR * state.curWind * windMod

                    // Ocean surf: 7-second rolling wave envelope
                    state.phaseOcean += twoPi * 0.14 * invSR
                    if state.phaseOcean > twoPi { state.phaseOcean -= twoPi }
                    let surf = powf(0.5 + 0.5 * sinf(state.phaseOcean), 2.2)
                    let oceanAlpha = 0.03 + surf * 0.14
                    state.lpOceanL += (pinkL - state.lpOceanL) * oceanAlpha
                    state.lpOceanR += (pinkR - state.lpOceanR) * oceanAlpha
                    let oceanL = state.lpOceanL * state.curOcean * (0.25 + 0.75 * surf)
                    let oceanR = state.lpOceanR * state.curOcean * (0.25 + 0.75 * surf)

                    // Night ambience: gentle distant cricket pulse
                    var nightSig: Float = 0
                    if state.curNight > 0.005 {
                        state.phaseCricket += twoPi * 4180.0 * invSR
                        if state.phaseCricket > twoPi { state.phaseCricket -= twoPi }
                        state.phaseCricketEnv += twoPi * 0.42 * invSR
                        if state.phaseCricketEnv > twoPi { state.phaseCricketEnv -= twoPi }
                        let chirpGate = max(0, sinf(state.phaseCricketEnv))
                        let trill = max(0, sinf(state.phaseCricketEnv * 28.0))
                        nightSig = sinf(state.phaseCricket) * chirpGate * trill * 0.028 * state.curNight
                    }

                    // Soft indoor room warmth
                    let roomL = state.lpWindL * state.curRoom * 0.45
                    let roomR = state.lpWindR * state.curRoom * 0.45

                    // Low muffled heartbeat thump during combat/high stress
                    var heartSig: Float = 0
                    if state.curHeartbeat > 0.005 {
                        state.phaseHeart += invSR * 1.15 // ~69 BPM
                        if state.phaseHeart >= 1.0 { state.phaseHeart -= 1.0 }
                        let t = state.phaseHeart
                        let env1: Float = (t < 0.09) ? sinf(t / 0.09 * .pi) : 0
                        let env2: Float = (t >= 0.18 && t < 0.26) ? sinf((t - 0.18) / 0.08 * .pi) * 0.65 : 0
                        let thumpPhase = t * twoPi * 52.0
                        heartSig = sinf(thumpPhase) * (env1 + env2) * 0.24 * state.curHeartbeat
                    }

                    let mixL = (rainL + windL + oceanL + roomL + nightSig + heartSig) * state.curMaster
                    let mixR = (rainR + windR + oceanR + roomR - nightSig * 0.7 + heartSig) * state.curMaster
                    outL[i] = max(-0.85, min(0.85, mixL))
                    outR[i] = max(-0.85, min(0.85, mixR))
                    state.sampleCount &+= 1
                }
                return noErr
            }

            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            try engine.start()
            self.audioEngine = engine
            self.sourceNode = node
            self.isEngineRunning = true
        } catch {
            self.isEngineRunning = false
        }
    }

    func stop() {
        audioEngine?.stop()
        audioEngine = nil
        sourceNode = nil
        isEngineRunning = false
    }
}

// MARK: - Reactive Ambient Atmosphere Overlay (Time-of-Day, Weather Particles, Danger Vignette)

struct AmbientAtmosphereView: View {
    @ObservedObject var hud: GameHUDState
    @Environment(\.colorScheme) private var colorScheme

    private var isRaining: Bool {
        let w = hud.weather.lowercased()
        return w.contains("rain") || w.contains("drizzle") || w.contains("thunder") || w.contains("storm")
    }

    private var isHeavyRain: Bool {
        let w = hud.weather.lowercased()
        return w.contains("heavy rain") || w.contains("thunder") || w.contains("storm")
    }

    private var isSnowing: Bool {
        let w = hud.weather.lowercased()
        return w.contains("snow") || w.contains("blizzard")
    }

    private var isBloodMoon: Bool {
        hud.moonState.lowercased().contains("blood")
    }

    private var dangerIntensity: Double {
        if hud.inCombat { return 0.32 }
        let stress = hud.stats.first(where: { $0.key == "stress" })?.fraction ?? 0
        let pain = hud.stats.first(where: { $0.key == "pain" })?.fraction ?? 0
        let peak = max(stress, pain)
        guard peak > 0.72 else { return 0 }
        return min(0.28, (peak - 0.72) * 1.0)
    }

    private var ambientTopColor: Color {
        if isBloodMoon {
            return Color.red.opacity(colorScheme == .light ? 0.10 : 0.18)
        }
        switch hud.dayState.lowercased() {
        case "dawn":
            return Color.orange.opacity(colorScheme == .light ? 0.11 : 0.14)
        case "dusk":
            return Color.pink.opacity(colorScheme == .light ? 0.10 : 0.14)
        case "night":
            return Color.indigo.opacity(colorScheme == .light ? 0.08 : 0.18)
        default:
            if isRaining {
                return Color.blue.opacity(colorScheme == .light ? 0.07 : 0.11)
            }
            if isSnowing {
                return Color.cyan.opacity(colorScheme == .light ? 0.08 : 0.11)
            }
            return Color.clear
        }
    }

    var body: some View {
        ZStack {
            // Subtle time-of-day / blood-moon top atmospheric wash (refracts through Liquid Glass pill!)
            LinearGradient(
                colors: [ambientTopColor, ambientTopColor.opacity(0.25), .clear],
                startPoint: .top,
                endPoint: .center
            )
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 1.2), value: hud.dayState)
            .animation(.easeInOut(duration: 1.2), value: hud.weather)
            .animation(.easeInOut(duration: 1.2), value: hud.moonState)

            // Lightweight live weather particles (30fps Canvas only while raining or snowing)
            if isRaining || isSnowing {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    Canvas { context, size in
                        let indoorScale = hud.isOutside ? 1.0 : 0.45
                        if isRaining {
                            let count = isHeavyRain ? 34 : 18
                            let streakColor = (colorScheme == .light ? Color.blue : Color.cyan)
                                .opacity(0.18 * indoorScale)
                            for i in 0..<count {
                                let seed = Double(i) * 1.6180339
                                let speed = (isHeavyRain ? 460.0 : 320.0) + (seed.truncatingRemainder(dividingBy: 1.0) * 140.0)
                                let xBase = ((seed * 317.3).truncatingRemainder(dividingBy: 1.0)) * (size.width + 60) - 30
                                let y = (t * speed + seed * 913.7).truncatingRemainder(dividingBy: size.height + 60) - 30
                                let len = isHeavyRain ? 18.0 : 12.0
                                var path = Path()
                                path.move(to: CGPoint(x: xBase, y: y))
                                path.addLine(to: CGPoint(x: xBase - 3.5, y: y + len))
                                context.stroke(path, with: .color(streakColor), lineWidth: 1.0)
                            }
                        } else if isSnowing {
                            let count = 24
                            let flakeColor = (colorScheme == .light ? Color.blue.opacity(0.22) : Color.white.opacity(0.26 * indoorScale))
                            for i in 0..<count {
                                let seed = Double(i) * 2.137
                                let speed = 32.0 + (seed.truncatingRemainder(dividingBy: 1.0) * 28.0)
                                let y = (t * speed + seed * 419.1).truncatingRemainder(dividingBy: size.height + 20) - 10
                                let drift = sin(t * 0.9 + seed * 5.0) * 16.0
                                let x = ((seed * 271.7).truncatingRemainder(dividingBy: 1.0)) * size.width + drift
                                let r = 1.6 + (seed.truncatingRemainder(dividingBy: 1.0) * 2.0)
                                let rect = CGRect(x: x, y: y, width: r * 2, height: r * 2)
                                context.fill(Path(ellipseIn: rect), with: .color(flakeColor))
                            }
                        }
                    }
                }
                .ignoresSafeArea()
            }

            // Subtle combat / high-stress crimson edge vignette
            if dangerIntensity > 0 {
                RadialGradient(
                    colors: [.clear, .clear, Color.red.opacity(dangerIntensity)],
                    center: .center,
                    startRadius: 120,
                    endRadius: 520
                )
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 0.8), value: dangerIntensity)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
