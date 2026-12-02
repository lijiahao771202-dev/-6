import SwiftUI

struct ToastOverlayView: View {
    let event: CelebrationEvent

    var body: some View {
        LiquidGlassCard(cornerRadius: 22) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(event.theme.primaryColor)
                        .frame(width: 34, height: 34)
                    Text("+\(event.delta)")
                        .font(.system(size: event.delta >= 100 ? 11 : 13.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(event.goalTitle)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(event.isUnlimited ? "累计 \(event.newCount)" : "\(event.newCount)/\(event.targetCount)")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(event.theme.primaryColor)
                    }
                    Text(event.message)
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
        }
        .padding(14)
        .frame(width: 324)
    }
}
