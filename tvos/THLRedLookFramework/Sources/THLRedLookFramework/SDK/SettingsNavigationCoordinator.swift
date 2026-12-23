import Foundation

@MainActor
public final class SettingsNavigationCoordinator: ObservableObject {
    public static let shared = SettingsNavigationCoordinator()

    public enum FocusTarget: Equatable {
        case resetOfficial
    }

    public struct Request: Identifiable, Equatable {
        public let id = UUID()
        public let category: SettingsCategory
        public let focusTarget: FocusTarget?
        public let notice: String?

        public init(category: SettingsCategory, focusTarget: FocusTarget? = nil, notice: String? = nil) {
            self.category = category
            self.focusTarget = focusTarget
            self.notice = notice
        }
    }

    @Published public private(set) var latestRequest: Request?

    public init() {}

    public func open(category: SettingsCategory, focusTarget: FocusTarget? = nil, notice: String? = nil) {
        latestRequest = Request(category: category, focusTarget: focusTarget, notice: notice)
    }

    #if !THL_APPSTORE_NO_BUILTIN_SOURCE
    public func openSourceReset() {
        open(
            category: .sources,
            focusTarget: .resetOfficial,
            notice: "检测到官方播放接口返回空数据，可能是旧会话或凭证已过期。已为您定位到「重置数据源与凭证」，按确认键重置后再返回播放。"
        )
    }
    #endif

    public func consumeRequest(id: UUID) {
        if latestRequest?.id == id {
            latestRequest = nil
        }
    }

    public func clearRequest() {
        latestRequest = nil
    }
}
