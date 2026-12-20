import SwiftUI

public struct TVCollapsedNavIndicator: View {
    public let tab: TVAppTab

    public init(tab: TVAppTab) {
        self.tab = tab
    }

    public var body: some View {
        HStack(spacing: 9) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(TVColors.primary.opacity(0.16))
                    .frame(width: 26, height: 26)

                Image(systemName: tab.icon)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(TVColors.primary)
            }

            Text(tab.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(TVColors.textPrimary)
        }
        .padding(.leading, 7)
        .padding(.trailing, 13)
        .padding(.vertical, 5)
        .background(
            Capsule(style: .continuous)
                .fill(TVColors.surfaceCard.opacity(0.92))
        )
        .overlay(
            Capsule(style: .continuous)
                .stroke(TVColors.borderMedium, lineWidth: 1)
        )
        .shadow(color: TVColors.cardShadow, radius: 10, x: 0, y: 4)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("nav.collapsedIndicator")
        .accessibilityLabel("当前栏目：\(tab.title)")
        .accessibilityValue(tab.rawValue)
    }
}

#Preview {
    VStack(spacing: 16) {
        ForEach(TVAppTab.allCases) { tab in
            TVCollapsedNavIndicator(tab: tab)
        }
    }
    .padding(32)
    .background(TVColors.backgroundGradient)
}
