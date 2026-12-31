import SwiftUI

public struct TVCatalogLoadingView: View {
    public let categoryName: String
    public let message: String?
    public let loadingIdentifier: String

    public init(
        categoryName: String,
        message: String? = nil,
        accessibilityIdentifier: String = "catalog.loading"
    ) {
        self.categoryName = categoryName
        self.message = message
        self.loadingIdentifier = accessibilityIdentifier
    }

    public var displayMessage: String {
        message ?? "正在载入【\(categoryName)】短剧..."
    }

    public static func litAmount(forIndex index: Int, cycleProgress: Double) -> Double {
        let clamped = min(max(cycleProgress, 0), 1)
        let start = 0.04 + Double(index) * 0.16
        let fadeOutStart = 0.86
        if clamped < start {
            return 0
        }
        if clamped >= fadeOutStart {
            let outProgress = min(max((clamped - fadeOutStart) / (1.0 - fadeOutStart), 0), 1)
            return max(0, 1.0 - outProgress)
        }
        let rise = min(max((clamped - start) / 0.14, 0), 1)
        return 1.0 - pow(1.0 - rise, 3)
    }

    public var body: some View {
        VStack(spacing: 22) {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
                let period = 1.6
                let elapsed = context.date.timeIntervalSinceReferenceDate
                let cycleProgress = elapsed.truncatingRemainder(dividingBy: period) / period
                TanghuluSkewerView(cycleProgress: cycleProgress)
                    .frame(width: 160, height: 200)
            }

            Text(displayMessage)
                .font(.system(size: 28, weight: .medium))
                .foregroundColor(TVColors.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier(loadingIdentifier)
        .accessibilityLabel(displayMessage)
    }
}

private struct TanghuluSkewerView: View {
    let cycleProgress: Double

    private let berrySize: CGFloat = 36
    private let berryIndices = [3, 2, 1, 0]

    var body: some View {
        ZStack(alignment: .top) {
            Capsule(style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.84, green: 0.67, blue: 0.45),
                            Color(red: 0.66, green: 0.47, blue: 0.28)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 6.5, height: 192)
                .padding(.top, 3)

            VStack(spacing: 2) {
                ForEach(berryIndices, id: \.self) { index in
                    let lit = TVCatalogLoadingView.litAmount(forIndex: index, cycleProgress: cycleProgress)
                    berryView(litAmount: lit)
                }
            }
            .padding(.top, 12)
        }
        .rotationEffect(.degrees(18))
    }

    private func berryView(litAmount: Double) -> some View {
        ZStack {
            Circle()
                .fill(TVColors.subtleSurfaceHigh)
                .overlay(
                    Circle()
                        .stroke(TVColors.borderMedium, lineWidth: 1.6)
                )

            Circle()
                .fill(
                    LinearGradient(
                        colors: [
                            TVColors.primaryHover,
                            TVColors.primary,
                            TVColors.inactiveRed
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    Circle()
                        .stroke(TVColors.pureWhite.opacity(0.32 * litAmount), lineWidth: 1.4)
                )
                .opacity(litAmount)

            Ellipse()
                .fill(TVColors.pureWhite.opacity(0.75 * litAmount))
                .frame(width: 12, height: 6.2)
                .rotationEffect(.degrees(-32))
                .offset(x: -7.2, y: -8.2)
        }
        .frame(width: berrySize, height: berrySize)
        .scaleEffect(0.88 + 0.16 * litAmount)
        .shadow(color: TVColors.primary.opacity(0.60 * litAmount), radius: 12 * litAmount, x: 0, y: 0)
    }
}

#Preview {
    TVCatalogLoadingView(categoryName: "漫剧")
        .background(TVColors.backgroundGradient)
}
