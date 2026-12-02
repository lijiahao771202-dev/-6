import SwiftUI

struct BurstParticle: Identifiable {
    let id = UUID()
    let angle: Double
    let distance: CGFloat
    let width: CGFloat
    let height: CGFloat
    let rotation: Double
    let color: Color
    let delay: Double
    let isStar: Bool
}

/// 高能即时反馈粒子层：冲击波光环 + 旋转礼花/星光喷射 + 弹性大号 +1
struct CelebrationParticleLayer: View {
    let triggerID: UUID?
    let theme: GoalTheme
    let intensity: ParticleIntensity

    enum ParticleIntensity {
        case subtle     // 普通 +1：冲击波 + 16 颗高速星光礼花 + 大号 +1
        case stage      // 满 10 次：双冲击波 + 36 颗绚丽彩色礼花
        case major      // 满 100 次 / 通关：全屏级 54 颗金色/彩虹礼花爆发
    }

    @State private var particles: [BurstParticle] = []
    @State private var animateOut = false
    @State private var showFloatingPlus = false
    @State private var ringScale: CGFloat = 0.2
    @State private var ringOpacity: Double = 0.0

    var body: some View {
        ZStack {
            // 1. 冲击波扩散光环
            Circle()
                .strokeBorder(
                    LinearGradient(
                        colors: [theme.primaryColor, theme.secondaryColor, .white],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: intensity == .subtle ? 2.5 : 4.0
                )
                .frame(width: 48, height: 48)
                .scaleEffect(ringScale)
                .opacity(ringOpacity)

            if intensity != .subtle {
                Circle()
                    .strokeBorder(Color.white.opacity(0.9), lineWidth: 2)
                    .frame(width: 40, height: 40)
                    .scaleEffect(ringScale * 1.35)
                    .opacity(ringOpacity * 0.7)
            }

            // 2. 高速星光 & 旋转礼花粒子
            ForEach(particles) { p in
                Group {
                    if p.isStar {
                        Image(systemName: "sparkle")
                            .font(.system(size: p.width * 1.4, weight: .bold))
                            .foregroundStyle(p.color)
                    } else {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(p.color)
                            .frame(width: p.width, height: p.height)
                    }
                }
                .shadow(color: p.color.opacity(0.7), radius: 3)
                .rotationEffect(.degrees(animateOut ? p.rotation : 0))
                .offset(
                    x: animateOut ? cos(p.angle) * p.distance : 0,
                    y: animateOut ? sin(p.angle) * p.distance + (intensity == .subtle ? -8 : 14) : 0
                )
                .scaleEffect(animateOut ? 0.15 : 1.15)
                .opacity(animateOut ? 0.0 : 1.0)
                .animation(
                    .spring(response: intensity == .subtle ? 0.62 : 0.85, dampingFraction: 0.72).delay(p.delay),
                    value: animateOut
                )
            }

            // 3. 醒目弹性 +1 飘字
            if showFloatingPlus {
                Text(intensity == .subtle ? "+1" : "LEVEL UP!")
                    .font(.system(size: intensity == .subtle ? 20 : 16, weight: .heavy, design: .rounded))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [theme.primaryColor, theme.secondaryColor],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .shadow(color: .white.opacity(0.85), radius: 5)
                    .offset(y: animateOut ? -48 : -6)
                    .opacity(animateOut ? 0 : 1)
                    .scaleEffect(animateOut ? 1.32 : 0.65)
                    .animation(.spring(response: 0.58, dampingFraction: 0.68), value: animateOut)
            }
        }
        .allowsHitTesting(false)
        .onChange(of: triggerID) { _, newValue in
            guard newValue != nil else { return }
            fire()
        }
    }

    private func fire() {
        let count: Int
        let minDist: CGFloat
        let maxDist: CGFloat
        switch intensity {
        case .subtle:
            count = 16
            minDist = 36
            maxDist = 92
        case .stage:
            count = 36
            minDist = 48
            maxDist = 148
        case .major:
            count = 54
            minDist = 60
            maxDist = 185
        }

        let vividPalette: [Color] = {
            if intensity == .subtle {
                return [
                    theme.primaryColor,
                    theme.secondaryColor,
                    .white,
                    Color(red: 1.0, green: 0.86, blue: 0.35) // 暖金点缀
                ]
            } else {
                return [
                    theme.primaryColor,
                    theme.secondaryColor,
                    Color(red: 1.0, green: 0.82, blue: 0.25),
                    Color(red: 1.0, green: 0.42, blue: 0.55),
                    Color(red: 0.32, green: 0.92, blue: 0.68),
                    .white
                ]
            }
        }()

        particles = (0..<count).map { idx in
            let baseAngle = (Double(idx) / Double(count)) * 2.0 * Double.pi
            let jitter = Double.random(in: -0.22...0.22)
            let isConfetti = idx % 3 != 0
            return BurstParticle(
                angle: baseAngle + jitter,
                distance: CGFloat.random(in: minDist...maxDist),
                width: isConfetti ? CGFloat.random(in: 4...7) : CGFloat.random(in: 5...9),
                height: isConfetti ? CGFloat.random(in: 7...12) : CGFloat.random(in: 5...9),
                rotation: Double.random(in: -320...320),
                color: vividPalette[idx % vividPalette.count],
                delay: Double.random(in: 0...0.05),
                isStar: !isConfetti
            )
        }

        // 重置状态
        animateOut = false
        showFloatingPlus = true
        ringScale = 0.25
        ringOpacity = 0.95

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.015) {
            animateOut = true
            withAnimation(.easeOut(duration: intensity == .subtle ? 0.42 : 0.65)) {
                ringScale = intensity == .subtle ? 2.4 : 3.6
                ringOpacity = 0.0
            }
        }

        let cleanupDelay: Double = intensity == .subtle ? 0.72 : 0.98
        DispatchQueue.main.asyncAfter(deadline: .now() + cleanupDelay) {
            showFloatingPlus = false
            particles = []
        }
    }
}
