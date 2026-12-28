import Foundation
import Combine

@MainActor
public final class LibraryViewModel: ObservableObject {
    @Published public var selectedTab: LibraryTab = .history
    @Published public var selectedFollowFilter: FollowState = .none
    @Published public var selectedReserveOnline: Bool = false
    @Published public var searchQuery: String = ""

    @Published private(set) var accountLists: [LibraryTab: [WatchEntry]] = [:]
    @Published private(set) var accountErrors: [LibraryTab: String] = [:]
    @Published private(set) var loadingTabs: Set<LibraryTab> = []
    @Published private(set) var loadingMoreTabs: Set<LibraryTab> = []
    @Published private(set) var officialLikes: [HongguoLikedVideo] = []
    @Published private(set) var officialAnchors: [Anchor] = []
    @Published private(set) var officialReservedComing: [HongguoSubscribeItem] = []
    @Published private(set) var officialReservedOnline: [HongguoSubscribeItem] = []
    @Published private(set) var moreTabs: Set<LibraryTab> = []
    private var failedRefresh: Set<LibraryTab> = []
    private var loadedTabs: Set<LibraryTab> = []
    private var offsets: [LibraryTab: Int] = [:]
    private var douyinOffset = 0
    private var emptyPages: [LibraryTab: Int] = [:]
    private var reserveOffsets: [Bool: Int] = [:]
    private var reserveMore: Set<Bool> = []
    private var reserveLoaded: Set<Bool> = []
    private var reserveFailed: Set<Bool> = []
    private var reserveLoading: Set<Bool> = []
    private var reserveLoadingMore: Set<Bool> = []
    private var reserveNeedsRefresh: Set<Bool> = []
    private var reserveSessionIds: [Bool: String] = [:]
    private var reserveEmptyPages: [Bool: Int] = [:]
    private var reserveErrors: [Bool: String] = [:]
    private var accountRevision: UInt64?
    private var ownerGeneration: UInt64 = 0
    private var loadTokenSequence: UInt64 = 0
    private var activeTabTokens: [LibraryTab: UInt64] = [:]
    private var activeReserveTokens: [Bool: UInt64] = [:]
    private var reserveVersionSeen: UInt64 = HongguoAccountModel.shared.reserveVersion
    private var customReserveRequestSet = false

    private static func isCancellationError(_ error: Error) -> Bool {
        if error is CancellationError || Task.isCancelled { return true }
        if let accountError = error as? HongguoAccountError {
            switch accountError {
            case .cancelled:
                return true
            case .preparation(let code):
                return code.uppercased() == "CANCELLED"
            default:
                return false
            }
        }
        if let urlError = error as? URLError, urlError.code == .cancelled {
            return true
        }
        let nsError = error as NSError
        return nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled
    }

    private func nextLoadToken() -> UInt64 {
        loadTokenSequence &+= 1
        return loadTokenSequence
    }

    private(set) var fixtureMode = false
    var officialAccount: Bool { fixtureMode || isAccountAvailable() }
    var isAccountAvailable: () -> Bool = { HongguoAccountModel.shared.loggedIn }
    var ownerRevision: () -> UInt64 = { HongguoAccountVault.shared.snapshot.revision }
    var followingRequest: (Int, Int) async throws -> HongguoCollectionPage<Anchor> = { try await HongguoAccountModel.shared.followingCreators(offset: $0, douyinOffset: $1) }
    var likesRequest: (Int) async throws -> HongguoCollectionPage<HongguoLikedVideo> = { try await HongguoAccountModel.shared.likedVideos(offset: $0) }
    var reserveRequest: (Int, Bool) async throws -> HongguoCollectionPage<HongguoSubscribeItem> = { try await HongguoAccountModel.shared.subscribedDramas(offset: $0, isOnline: $1) } {
        didSet { customReserveRequestSet = true }
    }
    var reserveSessionRequest: (Int, Bool, String) async throws -> HongguoCollectionPage<HongguoSubscribeItem> = {
        try await HongguoAccountModel.shared.subscribedDramas(offset: $0, isOnline: $1, sessionId: $2)
    }
    var removeReserveRequest: ([String], Bool) async throws -> Void = { try await HongguoAccountModel.shared.deleteSubscribedDramas($0, isOnline: $1) }
    var profileRequest: (String) async throws -> Anchor = { try await HongguoAccountModel.shared.creatorProfile($0) }

    func syncAccountOwner() {
        let revision = ownerRevision()
        guard revision != accountRevision else { return }
        accountRevision = revision; ownerGeneration &+= 1; accountLists = [:]; accountErrors = [:]; loadingTabs = []; loadingMoreTabs = []
        activeTabTokens = [:]; activeReserveTokens = [:]
        officialLikes = []; officialAnchors = []; officialReservedComing = []; officialReservedOnline = []
        moreTabs = []; loadedTabs = []; failedRefresh = []; offsets = [:]; douyinOffset = 0; emptyPages = [:]
        reserveOffsets = [:]; reserveMore = []; reserveLoaded = []; reserveFailed = []; reserveLoading = []; reserveLoadingMore = []
        reserveNeedsRefresh = []; reserveSessionIds = [:]; reserveEmptyPages = [:]; reserveErrors = [:]
        reserveVersionSeen = HongguoAccountModel.shared.reserveVersion
    }

    private func syncReservationFlagsForSelectedFilter() {
        let online = selectedReserveOnline
        if reserveLoading.contains(online) {
            loadingTabs.insert(.reservations)
        } else {
            loadingTabs.remove(.reservations)
        }
        if reserveLoadingMore.contains(online) {
            loadingMoreTabs.insert(.reservations)
        } else {
            loadingMoreTabs.remove(.reservations)
        }
        if reserveMore.contains(online) {
            moreTabs.insert(.reservations)
        } else {
            moreTabs.remove(.reservations)
        }
        accountErrors[.reservations] = reserveErrors[online]
    }

    func switchReserveFilter(_ online: Bool) {
        guard selectedReserveOnline != online else { return }
        selectedReserveOnline = online
        syncReservationFlagsForSelectedFilter()
        Task { await loadAccount(.reservations) }
    }

    func loadAccount(_ tab: LibraryTab, refresh: Bool = false, more: Bool = false) async {
        syncAccountOwner()
        if tab == .reservations {
            await loadReservations(online: selectedReserveOnline, refresh: refresh, more: more)
            return
        }
        let effectiveRefresh = refresh || failedRefresh.contains(tab)
        let isCurrentTabEmpty: Bool = {
            switch tab {
            case .anchors: return officialAnchors.isEmpty
            case .liked: return officialLikes.isEmpty
            default: return (accountLists[tab] ?? []).isEmpty
            }
        }()
        let shouldRefresh = effectiveRefresh || (!more && isCurrentTabEmpty && !loadedTabs.contains(tab))
        let revision = accountRevision!
        let generation = ownerGeneration
        guard officialAccount, !loadingTabs.contains(tab),
              shouldRefresh || (more ? moreTabs.contains(tab) : !loadedTabs.contains(tab)) else { return }
        let isPagination = !effectiveRefresh && more
        let token = nextLoadToken()
        activeTabTokens[tab] = token
        loadingTabs.insert(tab)
        if isPagination { loadingMoreTabs.insert(tab) } else { loadingMoreTabs.remove(tab) }
        accountErrors[tab] = nil
        defer {
            if accountRevision == revision && ownerGeneration == generation && activeTabTokens[tab] == token {
                loadingTabs.remove(tab)
                loadingMoreTabs.remove(tab)
            }
        }
        let offset = effectiveRefresh ? 0 : offsets[tab] ?? 0
        let douyin = effectiveRefresh ? 0 : douyinOffset
        do {
            switch tab {
            case .anchors:
                let page = try await followingRequest(offset, douyin)
                guard accountRevision == revision, ownerRevision() == revision, activeTabTokens[tab] == token else { return }
                try validateCursor(page, offset: offset, douyin: douyin)
                let previousCount = effectiveRefresh ? 0 : officialAnchors.count
                officialAnchors = merge(effectiveRefresh ? [] : officialAnchors, page.items, key: { $0.id })
                acceptPage(tab, page: page, offset: offset, refresh: effectiveRefresh, added: officialAnchors.count - previousCount)
                douyinOffset = page.douyinOffset
            case .liked:
                let page = try await likesRequest(offset)
                guard accountRevision == revision, ownerRevision() == revision, activeTabTokens[tab] == token else { return }
                try validateCursor(page, offset: offset, douyin: 0)
                let previousCount = effectiveRefresh ? 0 : officialLikes.count
                officialLikes = merge(effectiveRefresh ? [] : officialLikes, page.items, key: { $0.id })
                acceptPage(tab, page: page, offset: offset, refresh: effectiveRefresh, added: officialLikes.count - previousCount)
            default:
                let entries = try await HongguoAccountModel.shared.library(history: tab == .history)
                guard accountRevision == revision, ownerRevision() == revision, activeTabTokens[tab] == token else { return }
                accountLists[tab] = entries
            }
            failedRefresh.remove(tab)
            loadedTabs.insert(tab)
        } catch {
            guard accountRevision == revision, ownerRevision() == revision, activeTabTokens[tab] == token else { return }
            if Self.isCancellationError(error) { return }
            if refresh { failedRefresh.insert(tab) }
            accountErrors[tab] = (error as? HongguoAccountError)?.localizedDescription ?? "账号列表获取失败，请重试"
        }
    }

    private func loadReservations(online: Bool, refresh: Bool, more: Bool) async {
        let effectiveRefresh = refresh || reserveFailed.contains(online) || reserveNeedsRefresh.contains(online)
        let currentItems = online ? officialReservedOnline : officialReservedComing
        let shouldRefresh = effectiveRefresh || (!more && currentItems.isEmpty && !reserveLoaded.contains(online))
        let revision = accountRevision!
        let generation = ownerGeneration
        guard officialAccount,
              refresh || !reserveLoading.contains(online),
              shouldRefresh || (more ? reserveMore.contains(online) : !reserveLoaded.contains(online)) else { return }
        let isPagination = !effectiveRefresh && more
        let token = nextLoadToken()
        activeReserveTokens[online] = token
        reserveLoading.insert(online)
        if isPagination { reserveLoadingMore.insert(online) } else { reserveLoadingMore.remove(online) }
        reserveErrors[online] = nil
        syncReservationFlagsForSelectedFilter()
        defer {
            if accountRevision == revision && ownerGeneration == generation && activeReserveTokens[online] == token {
                reserveLoading.remove(online)
                reserveLoadingMore.remove(online)
                syncReservationFlagsForSelectedFilter()
            }
        }
        let offset = effectiveRefresh ? 0 : (reserveOffsets[online] ?? 0)
        let reqSessionId = effectiveRefresh ? "" : (reserveSessionIds[online] ?? "")
        do {
            let page: HongguoCollectionPage<HongguoSubscribeItem>
            if customReserveRequestSet {
                page = try await reserveRequest(offset, online)
            } else {
                page = try await reserveSessionRequest(offset, online, reqSessionId)
            }
            guard accountRevision == revision, ownerRevision() == revision, activeReserveTokens[online] == token else { return }
            try validateCursor(page, offset: offset, douyin: 0)
            let previous = effectiveRefresh ? [] : (online ? officialReservedOnline : officialReservedComing)
            let updated = merge(previous, page.items, key: { $0.key })
            if online { officialReservedOnline = updated } else { officialReservedComing = updated }
            let added = updated.count - previous.count
            reserveOffsets[online] = page.nextOffset ?? offset
            if !page.sessionId.isEmpty || effectiveRefresh {
                reserveSessionIds[online] = page.sessionId
            }
            if page.hasMore { reserveMore.insert(online) } else { reserveMore.remove(online) }
            reserveEmptyPages[online] = added == 0 ? (effectiveRefresh ? 0 : reserveEmptyPages[online] ?? 0) + 1 : 0
            if page.hasMore && reserveEmptyPages[online, default: 0] >= 3 {
                reserveErrors[online] = "连续多页暂无可展示内容，请稍后重试"
            }
            reserveFailed.remove(online)
            reserveNeedsRefresh.remove(online)
            reserveLoaded.insert(online)
            syncReservationFlagsForSelectedFilter()
        } catch {
            guard accountRevision == revision, ownerRevision() == revision, activeReserveTokens[online] == token else { return }
            if Self.isCancellationError(error) { return }
            reserveFailed.insert(online)
            let message = (error as? HongguoAccountError)?.localizedDescription ?? "我的预约获取失败，请重试"
            reserveErrors[online] = message
            syncReservationFlagsForSelectedFilter()
        }
    }

    private func validateCursor<T>(_ page: HongguoCollectionPage<T>, offset: Int, douyin: Int) throws {
        if page.hasMore {
            guard let next = page.nextOffset, next >= offset, next > offset || page.douyinOffset > douyin else {
                throw HongguoAccountError.interactionInvalid
            }
        }
    }

    private func acceptPage<T>(_ tab: LibraryTab, page: HongguoCollectionPage<T>, offset: Int, refresh: Bool, added: Int) {
        offsets[tab] = page.nextOffset ?? offset
        if page.hasMore { moreTabs.insert(tab) } else { moreTabs.remove(tab) }
        emptyPages[tab] = added == 0 ? (refresh ? 0 : emptyPages[tab] ?? 0) + 1 : 0
        if page.hasMore && emptyPages[tab, default: 0] >= 3 {
            accountErrors[tab] = "连续多页暂无可展示内容，请稍后重试"
        } else if page.hasMore && added == 0 {
            Task { await Task.yield(); if selectedTab == tab { await loadAccount(tab, more: true) } }
        }
    }

    private func merge<T>(_ previous: [T], _ incoming: [T], key: (T) -> String) -> [T] {
        var result = previous
        var indices = Dictionary(uniqueKeysWithValues: previous.enumerated().map { (key($0.element), $0.offset) })
        for row in incoming {
            if let index = indices[key(row)] { result[index] = row }
            else { indices[key(row)] = result.count; result.append(row) }
        }
        return result
    }

    func isRefreshing(_ tab: LibraryTab) -> Bool {
        loadingTabs.contains(tab) && !loadingMoreTabs.contains(tab)
    }

    func loadMoreIfNeeded(_ tab: LibraryTab, index: Int, count: Int) async {
        guard index >= count - 5, accountErrors[tab] == nil else { return }
        await loadAccount(tab, more: true)
    }

    private let store: LocalStore
    private var cancellables = Set<AnyCancellable>()

    public init(store: LocalStore = .shared) {
        self.store = store
        #if DEBUG
        configureCollectionFixtures()
        #endif
        store.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)

        HongguoAccountModel.shared.objectWillChange
            .sink { [weak self] _ in
                guard let self else { return }
                self.objectWillChange.send()
                Task { @MainActor in
                    self.syncAccountOwner()
                    let currentReserveVersion = HongguoAccountModel.shared.reserveVersion
                    if currentReserveVersion != self.reserveVersionSeen {
                        self.reserveVersionSeen = currentReserveVersion
                        self.reserveNeedsRefresh = [false, true]
                    }
                    if self.officialAccount && !HongguoAccountModel.shared.busy {
                        let isEmpty: Bool
                        let isLoaded: Bool
                        let needsReserveReload: Bool
                        switch self.selectedTab {
                        case .anchors:
                            isEmpty = self.officialAnchors.isEmpty
                            isLoaded = self.loadedTabs.contains(.anchors)
                            needsReserveReload = false
                        case .liked:
                            isEmpty = self.officialLikes.isEmpty
                            isLoaded = self.loadedTabs.contains(.liked)
                            needsReserveReload = false
                        case .reservations:
                            isEmpty = (self.selectedReserveOnline ? self.officialReservedOnline : self.officialReservedComing).isEmpty
                            isLoaded = self.reserveLoaded.contains(self.selectedReserveOnline)
                            needsReserveReload = self.reserveNeedsRefresh.contains(self.selectedReserveOnline)
                        default:
                            isEmpty = (self.accountLists[self.selectedTab] ?? []).isEmpty
                            isLoaded = self.loadedTabs.contains(self.selectedTab)
                            needsReserveReload = false
                        }
                        if (needsReserveReload || (isEmpty && !isLoaded)) && !self.loadingTabs.contains(self.selectedTab) && self.accountErrors[self.selectedTab] == nil {
                            await self.loadAccount(self.selectedTab)
                        }
                    }
                }
            }
            .store(in: &cancellables)
    }

    #if DEBUG
    private func configureCollectionFixtures() {
        guard let raw = ProcessInfo.processInfo.environment["THL_ACCOUNT_COLLECTION_FIXTURE"],
              let data = raw.data(using: .utf8),
              let fixture = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let anchors = fixture["creators"] as? [[String: Any]],
              let likes = fixture["items"] as? [[String: Any]] else { return }
        fixtureMode = true
        selectedTab = (fixture["initialTab"] as? String) == "reservations" ? .reservations : .anchors
        let size = max(1, fixture["pageSize"] as? Int ?? 10)
        if let reservations = fixture["reservations"] as? [[String: Any]] {
            reserveRequest = { offset, isOnline in
                let matched = reservations.filter { ($0["isOnline"] as? Bool ?? false) == isOnline }
                let end = min(offset + size, matched.count)
                let rows = offset < end ? Array(matched[offset..<end]) : []
                return HongguoCollectionPage(
                    items: rows.compactMap { HongguoSubscribeItem(row: $0, isOnlineTab: isOnline) },
                    hasMore: end < matched.count,
                    nextOffset: end
                )
            }
        }
        var failNextPage = fixture["failNextPageOnce"] as? Bool == true
        followingRequest = { offset, _ in
            try await Task.sleep(nanoseconds: 100_000_000)
            if offset > 0 && failNextPage { failNextPage = false; throw HongguoAccountError.network }
            let end = min(offset + size, anchors.count)
            let rows = offset < end ? Array(anchors[offset..<end]) : []
            return HongguoCollectionPage(items: rows.compactMap { Anchor(official: $0) }, hasMore: end < anchors.count, nextOffset: end)
        }
        likesRequest = { offset in
            let end = min(offset + size, likes.count)
            let rows = offset < end ? Array(likes[offset..<end]) : []
            return HongguoCollectionPage(items: rows.compactMap { HongguoLikedVideo(row: $0) }, hasMore: end < likes.count, nextOffset: end)
        }
        profileRequest = { id in
            guard let row = anchors.first(where: { $0["id"] as? String == id }), let anchor = Anchor(official: row) else {
                throw HongguoAccountError.interactionInvalid
            }
            return anchor
        }
    }
    #endif

    public var currentSource: String {
        let src = !JSSourceService.shared.activeSourceId.isEmpty ? JSSourceService.shared.activeSourceId : store.currentSourceId
        return src.isEmpty ? "hongguo" : src
    }

    public var historyList: [WatchEntry] {
        let target = currentSource.lowercased()
        let sourceMatched = store.history.filter { $0.drama.source.lowercased() == target }
        guard !searchQuery.isEmpty else { return sourceMatched }
        return sourceMatched.filter { $0.drama.title.localizedCaseInsensitiveContains(searchQuery) }
    }

    public var followedList: [Drama] {
        let target = currentSource.lowercased()
        let sourceMatched = store.followedDramas.filter { $0.source.lowercased() == target }
        let filtered: [Drama]
        if selectedFollowFilter == .none {
            filtered = sourceMatched
        } else {
            filtered = sourceMatched.filter { store.followState(for: $0.id) == selectedFollowFilter }
        }
        guard !searchQuery.isEmpty else { return filtered }
        return filtered.filter { $0.title.localizedCaseInsensitiveContains(searchQuery) }
    }

    public var likedList: [Drama] {
        guard officialAccount else { return [] }
        let all = officialLikes.compactMap(\.drama)
        guard !searchQuery.isEmpty else { return all }
        return all.filter { $0.title.localizedCaseInsensitiveContains(searchQuery) }
    }

    public var followedAnchorsList: [Anchor] {
        guard officialAccount else { return [] }
        let all = officialAnchors
        guard !searchQuery.isEmpty else { return all }
        return all.filter { $0.name.localizedCaseInsensitiveContains(searchQuery) }
    }

    var reservedList: [HongguoSubscribeItem] {
        guard officialAccount else { return [] }
        let all = selectedReserveOnline ? officialReservedOnline : officialReservedComing
        guard !searchQuery.isEmpty else { return all }
        return all.filter { $0.title.localizedCaseInsensitiveContains(searchQuery) }
    }

    func removeReservation(_ item: HongguoSubscribeItem) async throws {
        try await removeReserveRequest(item.deleteIds, item.isOnline)
        let matches: (HongguoSubscribeItem) -> Bool = { entry in
            entry.key == item.key
                || entry.seriesId == item.seriesId
                || (!item.itemId.isEmpty && entry.itemId == item.itemId)
        }
        officialReservedOnline.removeAll(where: matches)
        officialReservedComing.removeAll(where: matches)
        reserveVersionSeen = HongguoAccountModel.shared.reserveVersion
        await loadAccount(.reservations, refresh: true)
    }

    public func clearHistory() {
        store.clearHistory(for: currentSource)
    }

    public func removeHistory(dramaId: String) {
        store.removeHistory(dramaId: dramaId)
    }

    public func removeFollow(dramaId: String) {
        store.removeFollow(dramaId: dramaId)
    }
}
