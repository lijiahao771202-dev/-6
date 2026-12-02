import AppKit
import SwiftUI

private struct PhysicsParticle {
    let startX: CGFloat
    let startY: CGFloat
    let vx: CGFloat
    let vy: CGFloat
    let gravity: CGFloat
    let drag: CGFloat
    let width: CGFloat
    let height: CGFloat
    let color: Color
    let spinSpeed: Double
    let wobbleSpeed: Double
    let wobblePhase: Double
    let kind: ParticleShapeKind
}

private enum ParticleShapeKind {
    case confetti
    case circle
    case bubble     // 带镜面高光的液态彩虹泡泡
    case coin       // 旋转街机金币
    case spark      // 高能拖尾星火
}

private struct MeteorItem {
    let startX: CGFloat
    let startY: CGFloat
    let dx: CGFloat
    let dy: CGFloat
    let length: CGFloat
    let delay: Double
    let duration: Double
    let color: Color
}

private struct FireworkShell {
    let centerX: CGFloat
    let centerY: CGFloat
    let launchX: CGFloat
    let explodeTime: Double
    let colorA: Color
    let colorB: Color
    let spokeCount: Int
}

private struct FullScreenCelebrationView: View {
    let event: CelebrationEvent
    let originPoint: CGPoint
    let screenSize: CGSize
    let comboCount: Int

    @State private var startDate = Date()
    @State private var particles: [PhysicsParticle] = []
    @State private var meteors: [MeteorItem] = []
    @State private var shells: [FireworkShell] = []
    @State private var edgeFlashOpacity: Double = 0
    @State private var showHeroBanner = false
    @State private var plusPopProgress: CGFloat = 0

    private var isMajorBanner: Bool {
        switch event.kind {
        case .dailyGoalAchieved, .stageClear, .rankPromoted, .majorMilestone, .goalCompleted:
            return true
        case .criticalHit:
            return event.rarity == .legendary || event.rarity == .mythic
        case .increment:
            return false
        }
    }

    private var accentColor: Color {
        event.rarity == .common ? event.theme.primaryColor : event.rarity.accentColor
    }

    var body: some View {
        ZStack {
            // 1. 屏幕边缘能量呼吸光框（神话为彩虹边框，传说为金色，史诗为紫光）
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: edgeGradientColors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: isMajorBanner ? 11 : (event.rarity == .epic ? 8 : 5)
                )
                .blur(radius: isMajorBanner ? 16 : 9)
                .opacity(edgeFlashOpacity)
                .ignoresSafeArea()

            // 2. 120fps 全屏 6 大随机特效 Canvas
            TimelineView(.animation) { timeline in
                let elapsed = max(0, timeline.date.timeIntervalSince(startDate))
                Canvas { context, size in
                    drawShockwave(context: &context, elapsed: elapsed)

                    if event.visualStyle == .auroraSweep || event.rarity == .mythic {
                        drawAuroraSweep(context: &context, size: size, elapsed: elapsed)
                    }

                    if event.visualStyle == .energyBeam {
                        drawEnergyBeams(context: &context, elapsed: elapsed)
                    }

                    if !meteors.isEmpty {
                        drawMeteors(context: &context, elapsed: elapsed)
                    }

                    if !shells.isEmpty {
                        drawFireworks(context: &context, size: size, elapsed: elapsed)
                    }

                    drawParticles(context: &context, elapsed: elapsed)
                }
            }

            // 3. 点击位置能量飘字（含稀有度徽章 + +delta + COMBO）
            VStack(spacing: 3) {
                if let badge = event.rarity.badgeText {
                    Text(badge)
                        .font(.system(size: event.rarity == .mythic || event.rarity == .legendary ? 15 : 13, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 3.5)
                        .background(
                            LinearGradient(
                                colors: badgeGradientColors,
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            in: Capsule()
                        )
                        .shadow(color: accentColor.opacity(0.85), radius: 9)
                }

                Text("+\(event.delta)")
                    .font(.system(size: isMajorBanner ? 46 : (event.rarity != .common ? 40 : 34), weight: .black, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.white, accentColor, event.theme.primaryColor],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .shadow(color: accentColor.opacity(0.9), radius: 10, x: 0, y: 2)
                    .shadow(color: .black.opacity(0.25), radius: 4, x: 0, y: 2)

                if comboCount >= 2 {
                    Text(event.isFeverActive ? "🔥 FEVER ×\(comboCount)" : "🔥 COMBO ×\(comboCount)")
                        .font(.system(size: 12.5, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(
                            LinearGradient(
                                colors: event.isFeverActive
                                    ? [Color.orange, Color.pink]
                                    : [event.theme.primaryColor, event.theme.secondaryColor],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            in: Capsule()
                        )
                        .shadow(color: accentColor.opacity(0.7), radius: 6)
                }
            }
            .position(x: originPoint.x, y: originPoint.y - 26 - plusPopProgress * 72)
            .scaleEffect(0.6 + sin(Double(min(plusPopProgress * 2.2, 1.0)) * .pi / 2) * 0.65)
            .opacity(Double(max(0, 1.0 - max(0, (plusPopProgress - 0.55) / 0.45))))

            // 4. 升级 / 今日胜利 / 传说出金 / 神话降临：顶部原生液态玻璃皇冠横幅
            if isMajorBanner && showHeroBanner {
                VStack {
                    heroCelebrationBanner
                        .padding(.top, 54)
                    Spacer()
                }
                .transition(.asymmetric(
                    insertion: .move(edge: .top).combined(with: .scale(scale: 0.72)).combined(with: .opacity),
                    removal: .move(edge: .top).combined(with: .opacity)
                ))
            }
        }
        .frame(width: screenSize.width, height: screenSize.height)
        .allowsHitTesting(false)
        .onAppear {
            startDate = Date()
            spawnEffects()

            withAnimation(.easeOut(duration: 0.14)) {
                edgeFlashOpacity = isMajorBanner ? 0.96 : (event.rarity == .epic ? 0.82 : 0.62)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + (isMajorBanner ? 0.52 : 0.18)) {
                withAnimation(.easeOut(duration: isMajorBanner ? 0.80 : 0.35)) {
                    edgeFlashOpacity = 0
                }
            }

            withAnimation(.easeOut(duration: 0.92)) {
                plusPopProgress = 1.0
            }

            if isMajorBanner {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.66)) {
                    showHeroBanner = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.15) {
                    withAnimation(.easeIn(duration: 0.35)) {
                        showHeroBanner = false
                    }
                }
            }
        }
    }

    // MARK: - Canvas Drawing Routines

    private func drawShockwave(context: inout GraphicsContext, elapsed: Double) {
        let waveDuration: Double = isMajorBanner ? 0.68 : 0.46
        guard elapsed < waveDuration else { return }
        let p = CGFloat(elapsed / waveDuration)
        let eased = 1.0 - pow(1.0 - p, 3)
        let maxR: CGFloat = isMajorBanner ? 290 : (135 + CGFloat(min(comboCount, 10)) * 12)
        let r = 16 + maxR * eased
        let rect = CGRect(x: originPoint.x - r, y: originPoint.y - r, width: r * 2, height: r * 2)
        context.stroke(
            Path(ellipseIn: rect),
            with: .color(accentColor.opacity(Double(1.0 - p) * 0.85)),
            lineWidth: max(1, (isMajorBanner ? 8 : 5) * (1.0 - p))
        )
    }

    /// 重新设计的苹果极光质感：3 条交织流动的柔美液态丝绸光带 + 核心折射丝线 + 飘散星尘
    private func drawAuroraSweep(context: inout GraphicsContext, size: CGSize, elapsed: Double) {
        let dur: Double = 1.65
        guard elapsed < dur else { return }
        let progress = elapsed / dur
        // 丝滑淡入淡出包络
        let masterAlpha = sin(progress * .pi)
        let ribbonConfigs: [(yRatio: CGFloat, amp: CGFloat, freq: Double, speed: Double, width: CGFloat, c1: Color, c2: Color)] = [
            (0.28, 42, 0.0042, 3.6, 56, Color(red: 0.36, green: 0.82, blue: 1.0), Color(red: 0.66, green: 0.54, blue: 1.0)),
            (0.42, 54, 0.0034, 2.9, 68, Color(red: 0.58, green: 0.48, blue: 0.98), Color(red: 0.96, green: 0.56, blue: 0.86)),
            (0.56, 36, 0.0048, 4.1, 44, Color(red: 0.32, green: 0.92, blue: 0.82), Color(red: 0.56, green: 0.72, blue: 1.0))
        ]

        // 流动窗口：让光带像丝绸一样从左向右舒展划过，而不是整块硬矩形
        let headX = size.width * CGFloat(min(1.15, progress * 1.38))
        let tailX = size.width * CGFloat(max(-0.15, progress * 1.38 - 0.62))
        let span = max(1, headX - tailX)

        for (idx, cfg) in ribbonConfigs.enumerated() {
            var path = Path()
            let steps = 40
            for s in 0...steps {
                let frac = CGFloat(s) / CGFloat(steps)
                let x = tailX + span * frac
                let wave = sin(Double(x) * cfg.freq - elapsed * cfg.speed + Double(idx) * 1.7) * Double(cfg.amp)
                let drift = cos(Double(x) * 0.002 + elapsed * 2.2) * 18.0
                let slope = (0.5 - frac) * 90.0 // 优雅斜向弧度
                let y = size.height * cfg.yRatio + CGFloat(wave + drift) + slope
                if s == 0 {
                    path.move(to: CGPoint(x: x, y: y))
                } else {
                    path.addLine(to: CGPoint(x: x, y: y))
                }
            }

            let grad = Gradient(colors: [
                .clear,
                cfg.c1.opacity(masterAlpha * 0.42),
                cfg.c2.opacity(masterAlpha * 0.48),
                Color.white.opacity(masterAlpha * 0.35),
                .clear
            ])

            // 1. 柔美羽化极光丝绸层
            context.drawLayer { layer in
                layer.addFilter(.blur(radius: 22))
                layer.stroke(
                    path,
                    with: .linearGradient(grad, startPoint: CGPoint(x: tailX, y: 0), endPoint: CGPoint(x: headX, y: 0)),
                    style: StrokeStyle(lineWidth: cfg.width, lineCap: .round, lineJoin: .round)
                )
            }

            // 2. 极细晶莹折射核心高光丝线
            let coreGrad = Gradient(colors: [
                .clear,
                Color.white.opacity(masterAlpha * 0.55),
                cfg.c1.opacity(masterAlpha * 0.65),
                .clear
            ])
            context.stroke(
                path,
                with: .linearGradient(coreGrad, startPoint: CGPoint(x: tailX, y: 0), endPoint: CGPoint(x: headX, y: 0)),
                style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round)
            )
        }

        // 3. 沿丝绸光带飘洒闪烁的钻石星尘
        for i in 0..<24 {
            let seed = Double(i) * 1.6180339
            let frac = CGFloat((seed.truncatingRemainder(dividingBy: 1.0)))
            let x = tailX + span * frac
            let yBase = size.height * (0.26 + CGFloat((seed * 2.3).truncatingRemainder(dividingBy: 0.36)))
            let y = yBase + CGFloat(sin(elapsed * 4.5 + seed * 10.0) * 26.0)
            let twinkle = (0.4 + 0.6 * abs(sin(elapsed * 9.0 + seed * 7.0))) * masterAlpha
            let r: CGFloat = i % 3 == 0 ? 4.2 : 2.6
            let rect = CGRect(x: x - r / 2, y: y - r / 2, width: r, height: r)
            context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(twinkle)))
        }
    }

    private func drawEnergyBeams(context: inout GraphicsContext, elapsed: Double) {
        let dur: Double = 0.58
        guard elapsed < dur else { return }
        let p = CGFloat(elapsed / dur)
        let targets: [CGPoint] = [
            CGPoint(x: originPoint.x - 110, y: max(40, originPoint.y - 160)),
            CGPoint(x: originPoint.x, y: max(30, originPoint.y - 210)),
            CGPoint(x: originPoint.x + 110, y: max(40, originPoint.y - 160))
        ]
        for (i, target) in targets.enumerated() {
            let headT = min(1.0, p * 1.45)
            let tailT = max(0.0, headT - 0.42)
            let ctrl = CGPoint(
                x: (originPoint.x + target.x) * 0.5 + CGFloat(i - 1) * 45,
                y: min(originPoint.y, target.y) - 40
            )
            var path = Path()
            let steps = 14
            for s in 0...steps {
                let t = tailT + (headT - tailT) * (CGFloat(s) / CGFloat(steps))
                let pt = quadBezier(p0: originPoint, p1: ctrl, p2: target, t: t)
                if s == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            let alpha = Double(1.0 - p)
            context.stroke(path, with: .color(accentColor.opacity(alpha * 0.9)), lineWidth: 4.5 * (1.0 - p * 0.5))
            context.stroke(path, with: .color(Color.white.opacity(alpha * 0.85)), lineWidth: 1.8)
        }
    }

    private func quadBezier(p0: CGPoint, p1: CGPoint, p2: CGPoint, t: CGFloat) -> CGPoint {
        let inv = 1.0 - t
        return CGPoint(
            x: inv * inv * p0.x + 2 * inv * t * p1.x + t * t * p2.x,
            y: inv * inv * p0.y + 2 * inv * t * p1.y + t * t * p2.y
        )
    }

    private func drawMeteors(context: inout GraphicsContext, elapsed: Double) {
        for m in meteors {
            let localT = elapsed - m.delay
            guard localT > 0 && localT < m.duration else { continue }
            let p = CGFloat(localT / m.duration)
            let head = CGPoint(x: m.startX + m.dx * p, y: m.startY + m.dy * p)
            let norm = max(1, hypot(m.dx, m.dy))
            let tail = CGPoint(x: head.x - (m.dx / norm) * m.length, y: head.y - (m.dy / norm) * m.length)
            let alpha = sin(Double(p) * .pi)
            var path = Path()
            path.move(to: tail)
            path.addLine(to: head)
            context.stroke(
                path,
                with: .linearGradient(
                    Gradient(colors: [.clear, m.color.opacity(alpha * 0.85), .white.opacity(alpha)]),
                    startPoint: tail,
                    endPoint: head
                ),
                lineWidth: 3.5
            )
            let glowRect = CGRect(x: head.x - 5, y: head.y - 5, width: 10, height: 10)
            context.fill(Path(ellipseIn: glowRect), with: .color(.white.opacity(alpha)))
        }
    }

    private func drawFireworks(context: inout GraphicsContext, size: CGSize, elapsed: Double) {
        for sh in shells {
            if elapsed < sh.explodeTime {
                // 升空阶段光弹
                let p = CGFloat(elapsed / max(0.05, sh.explodeTime))
                let eased = 1.0 - pow(1.0 - p, 2)
                let x = sh.launchX + (sh.centerX - sh.launchX) * eased
                let y = size.height - 20 + (sh.centerY - (size.height - 20)) * eased
                let r = CGRect(x: x - 4, y: y - 4, width: 8, height: 8)
                context.fill(Path(ellipseIn: r), with: .color(.white))
                var trail = Path()
                trail.move(to: CGPoint(x: x, y: y))
                trail.addLine(to: CGPoint(x: x, y: y + 32))
                context.stroke(trail, with: .color(sh.colorA.opacity(0.75)), lineWidth: 2.5)
            } else {
                // 绽放阶段多层烟花星芒
                let bt = elapsed - sh.explodeTime
                let dur = 1.35
                guard bt < dur else { continue }
                let p = CGFloat(bt / dur)
                let eased = 1.0 - pow(1.0 - p, 3)
                let alpha = Double(max(0, 1.0 - pow(p, 1.6)))
                let maxR: CGFloat = 145
                for i in 0..<sh.spokeCount {
                    let angle = (Double(i) / Double(sh.spokeCount)) * 2.0 * .pi
                    let rad = maxR * eased
                    let x = sh.centerX + cos(angle) * rad
                    let y = sh.centerY + sin(angle) * rad + 48 * p * p
                    let dotR = CGRect(x: x - 3.2, y: y - 3.2, width: 6.4, height: 6.4)
                    let col = (i % 2 == 0) ? sh.colorA : sh.colorB
                    context.fill(Path(ellipseIn: dotR), with: .color(col.opacity(alpha)))

                    // 内圈第二层
                    let innerRad = maxR * 0.52 * eased
                    let ix = sh.centerX + cos(angle + 0.15) * innerRad
                    let iy = sh.centerY + sin(angle + 0.15) * innerRad + 34 * p * p
                    context.fill(Path(ellipseIn: CGRect(x: ix - 2.2, y: iy - 2.2, width: 4.4, height: 4.4)), with: .color(.white.opacity(alpha * 0.85)))
                }
            }
        }
    }

    private func drawParticles(context: inout GraphicsContext, elapsed: Double) {
        let lifeTime: Double = isMajorBanner ? 2.4 : 1.45
        guard elapsed < lifeTime else { return }

        for p in particles {
            let t = CGFloat(elapsed)
            let decay = (1.0 - exp(-p.drag * t)) / p.drag
            let x = p.startX + p.vx * decay + sin(Double(t) * p.wobbleSpeed + p.wobblePhase) * 14
            let y = p.startY + p.vy * decay + 0.5 * p.gravity * t * t

            let fadeStart = lifeTime * 0.56
            let alpha: Double = elapsed > fadeStart
                ? max(0, 1.0 - (elapsed - fadeStart) / (lifeTime - fadeStart))
                : 1.0

            switch p.kind {
            case .bubble:
                let r = p.width
                let rect = CGRect(x: x - r / 2, y: y - r / 2, width: r, height: r)
                context.fill(Path(ellipseIn: rect), with: .color(p.color.opacity(alpha * 0.24)))
                context.stroke(Path(ellipseIn: rect), with: .color(Color.white.opacity(alpha * 0.85)), lineWidth: 1.4)
                let spec = CGRect(x: x - r * 0.28, y: y - r * 0.28, width: r * 0.24, height: r * 0.24)
                context.fill(Path(ellipseIn: spec), with: .color(.white.opacity(alpha * 0.92)))

            case .coin:
                let spinW = max(2.5, p.width * CGFloat(abs(cos(Double(t) * p.spinSpeed + p.wobblePhase))))
                let rect = CGRect(x: x - spinW / 2, y: y - p.height / 2, width: spinW, height: p.height)
                context.fill(Path(ellipseIn: rect), with: .color(Color(red: 1.0, green: 0.82, blue: 0.20).opacity(alpha)))
                context.stroke(Path(ellipseIn: rect), with: .color(Color.white.opacity(alpha * 0.85)), lineWidth: 1.2)

            case .spark:
                let rect = CGRect(x: x - p.width / 2, y: y - p.width / 2, width: p.width, height: p.width)
                context.fill(Path(ellipseIn: rect), with: .color(p.color.opacity(alpha)))

            case .circle, .confetti:
                let flip = abs(cos(Double(t) * p.spinSpeed + p.wobblePhase))
                let h = max(2.0, p.height * CGFloat(flip))
                context.drawLayer { layerCtx in
                    layerCtx.opacity = alpha
                    layerCtx.translateBy(x: x, y: y)
                    layerCtx.rotate(by: .radians(Double(t) * p.spinSpeed * 0.6))
                    let rect = CGRect(x: -p.width / 2, y: -h / 2, width: p.width, height: h)
                    if p.kind == .circle {
                        layerCtx.fill(Path(ellipseIn: rect), with: .color(p.color))
                    } else {
                        layerCtx.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(p.color))
                    }
                }
            }
        }
    }

    // MARK: - Spawners

    private var edgeGradientColors: [Color] {
        switch event.rarity {
        case .mythic:
            return [.pink, .orange, .yellow, .green, .cyan, .purple]
        case .legendary:
            return [Color(red: 1.0, green: 0.86, blue: 0.25), Color.orange, Color(red: 1.0, green: 0.92, blue: 0.5)]
        case .epic:
            return [Color.purple, Color.pink, Color.cyan]
        default:
            return [event.theme.primaryColor.opacity(0.85), event.theme.secondaryColor.opacity(0.75), event.theme.primaryColor.opacity(0.85)]
        }
    }

    private var badgeGradientColors: [Color] {
        switch event.rarity {
        case .mythic: return [.pink, .purple, .cyan]
        case .legendary: return [Color(red: 1.0, green: 0.78, blue: 0.14), Color.orange]
        case .epic: return [Color.purple, Color.pink]
        case .rare: return [Color.blue, Color.cyan]
        case .common: return [event.theme.primaryColor, event.theme.secondaryColor]
        }
    }

    @ViewBuilder
    private var heroCelebrationBanner: some View {
        let content = HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: badgeGradientColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 44, height: 44)
                Image(systemName: event.rarity == .mythic ? "sparkles" : "crown.fill")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(event.message)
                    .font(.system(size: 16.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(.primary)
                Text(event.isUnlimited ? "\(event.goalTitle) · 已累计 \(event.newCount)" : "\(event.goalTitle) · 已达成 \(event.newCount) / \(event.targetCount)")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)

        if #available(macOS 26.0, *) {
            content.glassEffect(.regular.tint(accentColor.opacity(0.24)), in: .capsule)
        } else {
            content.background(.regularMaterial, in: Capsule())
        }
    }

    private func spawnEffects() {
        var list: [PhysicsParticle] = []
        let palette: [Color] = [
            accentColor,
            event.theme.primaryColor,
            event.theme.secondaryColor,
            Color(red: 1.0, green: 0.84, blue: 0.22),
            Color(red: 1.0, green: 0.38, blue: 0.56),
            Color(red: 0.28, green: 0.94, blue: 0.68),
            .white
        ]

        // 1. 按当前随机抽到的特效风格生成主粒子
        switch event.visualStyle {
        case .liquidBubbles:
            let count = 24 + min(16, comboCount * 3)
            for i in 0..<count {
                let angle = Double.random(in: -Double.pi * 0.88 ... -Double.pi * 0.12)
                let speed = CGFloat.random(in: 140...360)
                let size = CGFloat.random(in: 12...28)
                list.append(
                    PhysicsParticle(
                        startX: originPoint.x + CGFloat.random(in: -20...20),
                        startY: originPoint.y,
                        vx: cos(angle) * speed,
                        vy: sin(angle) * speed - 90,
                        gravity: -120, // 泡泡向上轻盈漂浮！
                        drag: 1.4,
                        width: size,
                        height: size,
                        color: palette[i % palette.count],
                        spinSpeed: 0,
                        wobbleSpeed: Double.random(in: 4...8),
                        wobblePhase: Double.random(in: 0...6.28),
                        kind: .bubble
                    )
                )
            }

        case .coinFountain:
            let count = 22 + min(14, comboCount * 3)
            for _ in 0..<count {
                let angle = Double.random(in: -Double.pi * 0.78 ... -Double.pi * 0.22)
                let speed = CGFloat.random(in: 380...680)
                list.append(
                    PhysicsParticle(
                        startX: originPoint.x,
                        startY: originPoint.y,
                        vx: cos(angle) * speed,
                        vy: sin(angle) * speed - 80,
                        gravity: 1180,
                        drag: 1.1,
                        width: 15,
                        height: 15,
                        color: Color(red: 1.0, green: 0.82, blue: 0.20),
                        spinSpeed: Double.random(in: 10...18),
                        wobbleSpeed: 2,
                        wobblePhase: Double.random(in: 0...6.28),
                        kind: .coin
                    )
                )
            }

        case .energyBeam:
            for i in 0..<28 {
                let angle = Double.random(in: -Double.pi ... 0)
                let speed = CGFloat.random(in: 240...540)
                list.append(
                    PhysicsParticle(
                        startX: originPoint.x,
                        startY: originPoint.y - 120,
                        vx: cos(angle) * speed,
                        vy: sin(angle) * speed,
                        gravity: 420,
                        drag: 1.8,
                        width: CGFloat.random(in: 4...8),
                        height: CGFloat.random(in: 4...8),
                        color: palette[i % palette.count],
                        spinSpeed: 8,
                        wobbleSpeed: 3,
                        wobblePhase: Double.random(in: 0...6.28),
                        kind: .spark
                    )
                )
            }

        case .meteorShower:
            meteors = (0..<6).map { idx in
                MeteorItem(
                    startX: CGFloat.random(in: screenSize.width * 0.15 ... screenSize.width * 0.85),
                    startY: CGFloat.random(in: 20 ... screenSize.height * 0.25),
                    dx: -CGFloat.random(in: 360...580),
                    dy: CGFloat.random(in: 180...340),
                    length: CGFloat.random(in: 110...180),
                    delay: Double(idx) * 0.08,
                    duration: Double.random(in: 0.55...0.85),
                    color: palette[idx % palette.count]
                )
            }

        case .auroraSweep, .confettiBurst, .fireworkBloom:
            let burstCount = isMajorBanner ? 44 : min(42, 24 + comboCount * 4)
            for i in 0..<burstCount {
                let angle = Double.random(in: -Double.pi * 0.92 ... -Double.pi * 0.08)
                let speed = CGFloat.random(in: isMajorBanner ? 360...780 : 260...560)
                list.append(
                    PhysicsParticle(
                        startX: originPoint.x,
                        startY: originPoint.y,
                        vx: cos(angle) * speed,
                        vy: sin(angle) * speed - 60,
                        gravity: 960,
                        drag: 1.55,
                        width: CGFloat.random(in: 6...11),
                        height: CGFloat.random(in: 9...16),
                        color: palette[i % palette.count],
                        spinSpeed: Double.random(in: 5...14),
                        wobbleSpeed: Double.random(in: 3...7),
                        wobblePhase: Double.random(in: 0...6.28),
                        kind: i % 4 == 0 ? .circle : .confetti
                    )
                )
            }
        }

        // 2. 传说 / 神话 / 阶段升级 / 今日胜利：追加升空烟花 + 双侧礼花大炮！
        if event.visualStyle == .fireworkBloom || isMajorBanner {
            let shellCount = event.rarity == .mythic ? 4 : 2
            var builtShells: [FireworkShell] = []
            for idx in 0..<shellCount {
                let denom = CGFloat(max(1, shellCount - 1))
                let ratio = 0.28 + 0.44 * (CGFloat(idx) / denom)
                let cx = screenSize.width * ratio
                let cy = screenSize.height * CGFloat.random(in: 0.22...0.38)
                let lx = screenSize.width * (idx % 2 == 0 ? 0.22 : 0.78)
                builtShells.append(
                    FireworkShell(
                        centerX: cx,
                        centerY: cy,
                        launchX: lx,
                        explodeTime: 0.28 + Double(idx) * 0.16,
                        colorA: palette[idx % palette.count],
                        colorB: palette[(idx + 3) % palette.count],
                        spokeCount: 22
                    )
                )
            }
            shells = builtShells

            let cannonCount = event.rarity == .mythic ? 60 : 40
            for i in 0..<cannonCount {
                let leftAngle = Double.random(in: -Double.pi * 0.44 ... -Double.pi * 0.16)
                let leftSpeed = CGFloat.random(in: 820...1480)
                list.append(
                    PhysicsParticle(
                        startX: 24,
                        startY: screenSize.height - 24,
                        vx: cos(leftAngle) * leftSpeed,
                        vy: sin(leftAngle) * leftSpeed,
                        gravity: 780,
                        drag: 1.15,
                        width: CGFloat.random(in: 7...13),
                        height: CGFloat.random(in: 12...20),
                        color: palette[i % palette.count],
                        spinSpeed: Double.random(in: 6...15),
                        wobbleSpeed: Double.random(in: 4...8),
                        wobblePhase: Double.random(in: 0...6.28),
                        kind: i % 5 == 0 ? .circle : .confetti
                    )
                )

                let rightAngle = Double.random(in: -Double.pi * 0.84 ... -Double.pi * 0.56)
                let rightSpeed = CGFloat.random(in: 820...1480)
                list.append(
                    PhysicsParticle(
                        startX: screenSize.width - 24,
                        startY: screenSize.height - 24,
                        vx: cos(rightAngle) * rightSpeed,
                        vy: sin(rightAngle) * rightSpeed,
                        gravity: 780,
                        drag: 1.15,
                        width: CGFloat.random(in: 7...13),
                        height: CGFloat.random(in: 12...20),
                        color: palette[(i + 2) % palette.count],
                        spinSpeed: Double.random(in: 6...15),
                        wobbleSpeed: Double.random(in: 4...8),
                        wobblePhase: Double.random(in: 0...6.28),
                        kind: i % 5 == 0 ? .circle : .confetti
                    )
                )
            }
        }

        particles = list
    }
}

@MainActor
final class FullScreenCelebrationController {
    private var panel: NSPanel?
    private var hideWorkItem: DispatchWorkItem?
    private var lastTriggerTime: Date = .distantPast
    private var comboCount: Int = 0

    func celebrate(event: CelebrationEvent) {
        hideWorkItem?.cancel()

        let now = Date()
        if now.timeIntervalSince(lastTriggerTime) <= 15.0 {
            comboCount += 1
        } else {
            comboCount = 1
        }
        lastTriggerTime = now

        guard let screen = currentScreen() else { return }
        let frame = screen.frame

        let mouse = NSEvent.mouseLocation
        let localX = max(80, min(frame.width - 80, mouse.x - frame.minX))
        let localY = max(80, min(frame.height - 80, frame.maxY - mouse.y))
        let origin = CGPoint(x: localX, y: localY)

        if panel == nil {
            let p = NSPanel(
                contentRect: frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.level = .screenSaver
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            self.panel = p
        }

        guard let panel else { return }
        panel.setFrame(frame, display: true)

        let view = FullScreenCelebrationView(
            event: event,
            originPoint: origin,
            screenSize: frame.size,
            comboCount: comboCount
        )
        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = []
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hosting
        panel.orderFrontRegardless()

        let duration: Double = {
            if event.rarity == .mythic || event.rarity == .legendary { return 2.65 }
            switch event.kind {
            case .increment: return 1.50
            case .criticalHit: return 1.85
            case .dailyGoalAchieved, .stageClear, .rankPromoted, .majorMilestone, .goalCompleted: return 2.60
            }
        }()

        let work = DispatchWorkItem { [weak self] in
            self?.panel?.orderOut(nil)
            self?.panel?.contentView = nil
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    private func currentScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
    }
}
