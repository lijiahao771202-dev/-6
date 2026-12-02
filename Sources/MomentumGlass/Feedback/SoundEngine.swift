import AVFoundation
import Foundation

/// 4 套实时合成高质感音效包：液态水滴 / 机械键盘 / 游戏金币 / 疗愈颂钵
final class SoundEngine {
    static let shared = SoundEngine()

    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let sampleRate: Double = 44100.0
    private let format: AVAudioFormat
    private var isEngineReady = false

    private let scaleFrequencies: [Double] = [
        523.25, // C5
        587.33, // D5
        659.25, // E5
        783.99, // G5
        880.00, // A5
        1046.50, // C6
        1174.66, // D6
        1318.51, // E6
        1567.98  // G6
    ]

    private init() {
        self.format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        setupEngine()
    }

    private func setupEngine() {
        engine.attach(playerNode)
        engine.connect(playerNode, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0.95
        do {
            try engine.start()
            isEngineReady = true
        } catch {
            isEngineReady = false
        }
    }

    private func ensureRunning() -> Bool {
        if !isEngineReady {
            setupEngine()
        } else if !engine.isRunning {
            try? engine.start()
        }
        return engine.isRunning
    }

    func preview(pack: SoundPack) {
        play(for: .increment(stepInStage: 4, stageSize: 10), pack: pack)
    }

    func play(for kind: CelebrationKind, pack: SoundPack = .droplet) {
        guard ensureRunning() else { return }
        switch kind {
        case .increment(let step, let stageSize):
            let isOneAway = stageSize >= 2 && step == stageSize - 1
            let progressRatio = Double(max(0, step - 1)) / Double(max(1, stageSize - 1))
            let mappedIndex = Int(round(progressRatio * Double(min(5, scaleFrequencies.count - 1))))
            let index = max(0, min(scaleFrequencies.count - 1, mappedIndex))
            let baseFreq = scaleFrequencies[index]
            switch pack {
            case .droplet:
                if isOneAway {
                    // 临门一脚“未完待续”悬念音（G5 -> B5 导音悬停，让人本能想听下一拍主音解决）
                    let notes: [(Double, Double, Float)] = [
                        (783.99, 0.00, 0.48),   // G5
                        (987.77, 0.055, 0.68),  // B5 (leading tone tension!)
                        (1479.98, 0.055, 0.22)  // F#6 airy shimmer
                    ]
                    schedule(makeRichChimeBuffer(notes: notes, noteDuration: 0.42, withKick: true))
                } else {
                    let notes: [(Double, Double, Float)] = [
                        (baseFreq * 0.75, 0.00, 0.42),
                        (baseFreq, 0.042, 0.68),
                        (baseFreq * 1.5, 0.042, 0.24)
                    ]
                    schedule(makeRichChimeBuffer(notes: notes, noteDuration: 0.34, withKick: true))
                }

            case .mechanical:
                let boost = isOneAway ? 0.16 : 0.0
                schedule(makeMechanicalClickBuffer(pitchFactor: 1.0 + Double(index) * 0.04 + boost))

            case .arcade:
                if isOneAway {
                    // 蓄力满槽前最后一下：三连上扬悬停音
                    let notes: [(Double, Double, Float)] = [
                        (783.99, 0.00, 0.54),
                        (987.77, 0.048, 0.64),
                        (1174.66, 0.096, 0.58)
                    ]
                    schedule(makeArcadeCoinBuffer(notes: notes, noteDuration: 0.28))
                } else {
                    // 经典游戏金币双音跳升（随步数爬升）
                    let notes: [(Double, Double, Float)] = [
                        (baseFreq * 1.25, 0.00, 0.56),
                        (baseFreq * 1.875, 0.055, 0.66)
                    ]
                    schedule(makeArcadeCoinBuffer(notes: notes, noteDuration: 0.24))
                }

            case .zen:
                // 温润颂钵/木鱼敲击 + 临门一脚略高的悬停泛音
                let freq = isOneAway ? 493.88 : baseFreq * 0.55
                schedule(makeZenBowlBuffer(baseFreq: freq, duration: isOneAway ? 0.60 : 0.52))
            }

        case .criticalHit:
            // ✨ 金色暴击：璀璨高音闪耀三连和弦
            let notes: [(Double, Double, Float)] = [
                (783.99, 0.00, 0.55),
                (1046.50, 0.045, 0.62),
                (1318.51, 0.090, 0.68),
                (1567.98, 0.135, 0.74),
                (2093.00, 0.135, 0.38)
            ]
            schedule(makeRichChimeBuffer(notes: notes, noteDuration: 0.56, withKick: true))

        case .dailyGoalAchieved, .rankPromoted:
            // 🏆 今日胜利 / 称号晋升：明快凯旋五音和弦
            let notes: [(Double, Double, Float)] = [
                (523.25, 0.00, 0.56),
                (659.25, 0.06, 0.60),
                (783.99, 0.12, 0.64),
                (1046.50, 0.18, 0.72),
                (1318.51, 0.25, 0.72),
                (1567.98, 0.25, 0.42)
            ]
            schedule(makeRichChimeBuffer(notes: notes, noteDuration: 0.72, withKick: true))

        case .stageClear:
            let notes: [(Double, Double, Float)] = [
                (523.25, 0.00, 0.55),
                (659.25, 0.065, 0.58),
                (783.99, 0.130, 0.62),
                (1046.50, 0.195, 0.72),
                (1318.51, 0.195, 0.36),
                (1567.98, 0.240, 0.32)
            ]
            schedule(makeRichChimeBuffer(notes: notes, noteDuration: 0.62, withKick: true))

        case .majorMilestone:
            let notes: [(Double, Double, Float)] = [
                (523.25, 0.00, 0.55),
                (659.25, 0.055, 0.58),
                (783.99, 0.110, 0.60),
                (1046.50, 0.165, 0.65),
                (1318.51, 0.220, 0.68),
                (1567.98, 0.285, 0.74),
                (2093.00, 0.285, 0.40)
            ]
            schedule(makeRichChimeBuffer(notes: notes, noteDuration: 0.85, withKick: true))

        case .goalCompleted:
            let notes: [(Double, Double, Float)] = [
                (523.25, 0.00, 0.58),
                (659.25, 0.06, 0.60),
                (783.99, 0.12, 0.62),
                (1046.50, 0.18, 0.68),
                (1318.51, 0.25, 0.70),
                (1567.98, 0.32, 0.72),
                (2093.00, 0.40, 0.76),
                (2637.02, 0.40, 0.36)
            ]
            schedule(makeRichChimeBuffer(notes: notes, noteDuration: 1.0, withKick: true))
        }
    }

    func playUndo() {
        guard ensureRunning() else { return }
        let frameCount = AVAudioFrameCount(sampleRate * 0.16)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount
        guard let channel = buffer.floatChannelData?[0] else { return }
        var phase = 0.0
        let twoPi = 2.0 * Double.pi
        for i in 0..<Int(frameCount) {
            let t = Double(i) / sampleRate
            let env = min(1.0, t / 0.004) * exp(-t * 20.0)
            let freq = 420.0 - 130.0 * (t / 0.16)
            phase += twoPi * freq / sampleRate
            channel[i] = Float(sin(phase) * env) * 0.30
        }
        schedule(buffer)
    }

    private func schedule(_ buffer: AVAudioPCMBuffer) {
        playerNode.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        if !playerNode.isPlaying {
            playerNode.play()
        }
    }

    private func makeRichChimeBuffer(notes: [(Double, Double, Float)], noteDuration: Double, withKick: Bool) -> AVAudioPCMBuffer {
        let maxStart = notes.map(\.1).max() ?? 0
        let totalDuration = maxStart + noteDuration
        let frameCount = AVAudioFrameCount(sampleRate * totalDuration)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount

        guard let channel = buffer.floatChannelData?[0] else { return buffer }
        for i in 0..<Int(frameCount) { channel[i] = 0 }

        let twoPi = 2.0 * Double.pi
        for (freq, startTime, amp) in notes {
            let startSample = Int(startTime * sampleRate)
            let noteSamples = Int(noteDuration * sampleRate)
            for j in 0..<noteSamples {
                let idx = startSample + j
                if idx >= Int(frameCount) { break }
                let t = Double(j) / sampleRate
                let attack = min(1.0, t / 0.002)
                let decay = exp(-t * 6.8)
                let env = attack * decay
                let bend = 1.0 + 0.025 * exp(-t * 70.0) * (1.0 - exp(-t * 280.0))
                let f = freq * bend

                let h1 = sin(twoPi * f * t)
                let h2 = sin(twoPi * f * 2.0 * t) * 0.36 * exp(-t * 11.0)
                let h3 = sin(twoPi * f * 3.0 * t) * 0.16 * exp(-t * 18.0)
                let sparkle = sin(twoPi * f * 4.02 * t) * 0.09 * exp(-t * 26.0)
                let sample = Float((h1 + h2 + h3 + sparkle) * env) * amp
                channel[idx] = tanh(channel[idx] + sample)
            }
        }

        if withKick {
            let punchSamples = min(Int(frameCount), Int(0.085 * sampleRate))
            var punchPhase = 0.0
            for i in 0..<punchSamples {
                let t = Double(i) / sampleRate
                let env = min(1.0, t / 0.002) * exp(-t * 36.0)
                let freq = 155.0 * exp(-t * 22.0) + 52.0
                punchPhase += twoPi * freq / sampleRate
                let kick = Float(sin(punchPhase) * env) * 0.42
                channel[i] = tanh(channel[i] + kick)
            }
        }
        return buffer
    }

    /// 机械青轴清脆按压 + 触底回弹
    private func makeMechanicalClickBuffer(pitchFactor: Double) -> AVAudioPCMBuffer {
        let duration = 0.14
        let frameCount = AVAudioFrameCount(sampleRate * duration)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount
        guard let channel = buffer.floatChannelData?[0] else { return buffer }

        let twoPi = 2.0 * Double.pi
        for i in 0..<Int(frameCount) {
            let t = Double(i) / sampleRate
            // 第一下干脆金属青轴“咔”
            let click1Env = exp(-t * 180.0)
            let noise = Double.random(in: -1...1) * 0.45 * exp(-t * 260.0)
            let click1 = (sin(twoPi * 2650.0 * pitchFactor * t) * 0.65 + noise) * click1Env

            // 28ms 后清脆触底“哒”
            let t2 = max(0, t - 0.028)
            let click2Env = t >= 0.028 ? exp(-t2 * 95.0) : 0.0
            let click2 = (sin(twoPi * 1180.0 * pitchFactor * t2) * 0.55 + sin(twoPi * 380.0 * t2) * 0.45) * click2Env

            channel[i] = tanh(Float(click1 + click2) * 0.92)
        }
        return buffer
    }

    /// 现代独立游戏金币连击音
    private func makeArcadeCoinBuffer(notes: [(Double, Double, Float)], noteDuration: Double) -> AVAudioPCMBuffer {
        let maxStart = notes.map(\.1).max() ?? 0
        let totalDuration = maxStart + noteDuration
        let frameCount = AVAudioFrameCount(sampleRate * totalDuration)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount
        guard let channel = buffer.floatChannelData?[0] else { return buffer }
        for i in 0..<Int(frameCount) { channel[i] = 0 }

        let twoPi = 2.0 * Double.pi
        for (freq, startTime, amp) in notes {
            let startSample = Int(startTime * sampleRate)
            let noteSamples = Int(noteDuration * sampleRate)
            for j in 0..<noteSamples {
                let idx = startSample + j
                if idx >= Int(frameCount) { break }
                let t = Double(j) / sampleRate
                let env = min(1.0, t / 0.002) * exp(-t * 11.5)
                // 柔和方波 + 三角波混合，既清脆游戏感又不刺耳
                let s1 = sin(twoPi * freq * t)
                let s3 = sin(twoPi * freq * 3.0 * t) * 0.22
                let s5 = sin(twoPi * freq * 5.0 * t) * 0.08
                channel[idx] = tanh(channel[idx] + Float((s1 + s3 + s5) * env) * amp)
            }
        }
        return buffer
    }

    /// 温润木鱼敲击 + 颂钵泛音共鸣
    private func makeZenBowlBuffer(baseFreq: Double, duration: Double) -> AVAudioPCMBuffer {
        let frameCount = AVAudioFrameCount(sampleRate * duration)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
        buffer.frameLength = frameCount
        guard let channel = buffer.floatChannelData?[0] else { return buffer }

        let twoPi = 2.0 * Double.pi
        for i in 0..<Int(frameCount) {
            let t = Double(i) / sampleRate
            // 木质短促敲击
            let woodEnv = min(1.0, t / 0.002) * exp(-t * 42.0)
            let wood = sin(twoPi * (baseFreq * 1.4) * t) * woodEnv * 0.45

            // 颂钵温润长尾共鸣
            let bowlEnv = min(1.0, t / 0.008) * exp(-t * 4.8)
            let beat = 1.0 + 0.08 * sin(twoPi * 5.2 * t)
            let bowl = (sin(twoPi * baseFreq * t) + sin(twoPi * baseFreq * 2.756 * t) * 0.22 * exp(-t * 9.0)) * bowlEnv * beat * 0.58

            channel[i] = tanh(Float(wood + bowl))
        }
        return buffer
    }
}
