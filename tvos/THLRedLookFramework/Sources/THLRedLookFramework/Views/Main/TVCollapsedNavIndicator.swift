import SwiftUI

public struct TVCollapsedNavIndicator: View {
    @ObservedObject private var accountModel = HongguoAccountModel.shared
    public let tab: TVAppTab
    public let presentation: TVTabPresentation?

    public init(tab: TVAppTab, presentation: TVTabPresentation? = nil) {
        self.tab = tab
        self.presentation = presentation
    }

    private var resolvedPresentation: TVTabPresentation {
        presentation ?? tab.presentation(
            loggedIn: accountModel.loggedIn,
            nickname: accountModel.account?.nickname,
            avatar: accountModel.account?.avatar
        )
    }

    public var body: some View {
        HStack(spacing: 9) {
            if resolvedPresentation.isAccountAvatar {
                TVNavigationAvatarIcon(
                    avatarURL: resolvedPresentation.avatarURL,
                    displayName: resolvedPresentation.title,
                    size: 26,
                    isFocused: false,
                    isSelected: true
                )
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(TVColors.primary.opacity(0.16))
                        .frame(width: 26, height: 26)

                    Image(systemName: resolvedPresentation.systemIcon)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(TVColors.primary)
                }
            }

            Text(resolvedPresentation.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(TVColors.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 160, alignment: .leading)
        }
        .padding(.leading, 7)
        .padding(.trailing, 13)
        .padding(.vertical, 5)
        .tvLiquidGlassCapsule(.capsule)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("nav.collapsedIndicator")
        .accessibilityLabel("当前栏目：\(resolvedPresentation.title)")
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
