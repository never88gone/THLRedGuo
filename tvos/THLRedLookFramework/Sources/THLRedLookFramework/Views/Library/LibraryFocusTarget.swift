import Foundation

public enum LibraryFocusTarget: Hashable {
    case mainTab(LibraryTab)
    case followFilter(FollowState)
    case reservationFilter(Bool)
    case clearHistory
    case account
    case refresh
    case loadMore
    case card(String)
    case anchorCard(String)
    case emptyAction
}

public enum LibraryLoadingPresentation: Equatable {
    case none
    case inlineRefresh
    case emptyCentered

    public static func resolve(
        officialAccount: Bool,
        isListEmpty: Bool,
        isLoading: Bool,
        isRefreshing: Bool
    ) -> LibraryLoadingPresentation {
        guard officialAccount, isLoading else { return .none }
        if isListEmpty { return .emptyCentered }
        return isRefreshing ? .inlineRefresh : .none
    }

    public static func showsBottomLoadMore(
        officialAccount: Bool,
        hasMore: Bool,
        hasError: Bool,
        isListEmpty: Bool,
        isLoading: Bool,
        isRefreshing: Bool
    ) -> Bool {
        officialAccount && hasMore && !hasError && !isRefreshing && !(isListEmpty && isLoading)
    }
}

public enum LibraryFocusRouter {
    public static func topActionTarget(
        officialAccount: Bool,
        tab: LibraryTab,
        hasEntries: Bool
    ) -> LibraryFocusTarget? {
        if officialAccount { return .refresh }
        if tab == .history && hasEntries { return .clearHistory }
        return nil
    }

    public static func inlineFilterTarget(
        officialAccount: Bool,
        tab: LibraryTab,
        reserveOnline: Bool,
        followFilter: FollowState
    ) -> LibraryFocusTarget? {
        if officialAccount && tab == .reservations {
            return .reservationFilter(reserveOnline)
        }
        if !officialAccount && tab == .follows {
            return .followFilter(followFilter)
        }
        return nil
    }

    public static func accountDownTarget(
        topAction: LibraryFocusTarget?,
        inlineFilter: LibraryFocusTarget?,
        firstCard: LibraryFocusTarget,
        isEmptyLoading: Bool,
        tab: LibraryTab
    ) -> LibraryFocusTarget {
        if let topAction { return topAction }
        if let inlineFilter { return inlineFilter }
        return isEmptyLoading ? .mainTab(tab) : firstCard
    }

    public static func topActionDownTarget(
        inlineFilter: LibraryFocusTarget?,
        firstCard: LibraryFocusTarget,
        isEmptyLoading: Bool,
        tab: LibraryTab
    ) -> LibraryFocusTarget {
        if let inlineFilter { return inlineFilter }
        return isEmptyLoading ? .mainTab(tab) : firstCard
    }

    public static func filterUpTarget(topAction: LibraryFocusTarget?) -> LibraryFocusTarget {
        topAction ?? .account
    }

    public static func contentUpTarget(
        inlineFilter: LibraryFocusTarget?,
        topAction: LibraryFocusTarget?
    ) -> LibraryFocusTarget {
        inlineFilter ?? topAction ?? .account
    }

    public static func sidebarRightTarget(
        isEmptyLoading: Bool,
        inlineFilter: LibraryFocusTarget?,
        topAction: LibraryFocusTarget?,
        firstCard: LibraryFocusTarget
    ) -> LibraryFocusTarget {
        if isEmptyLoading {
            return inlineFilter ?? topAction ?? .account
        }
        return firstCard
    }
}
