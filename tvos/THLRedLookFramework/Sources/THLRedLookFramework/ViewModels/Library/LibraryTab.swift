import Foundation

public enum LibraryTab: String, CaseIterable, Identifiable {
    case history = "history"
    case follows = "follows"
    case liked = "liked"
    case anchors = "anchors"
    case reservations = "reservations"

    @MainActor
    public static var visibleTabs: [LibraryTab] {
        #if THL_APPSTORE_NO_BUILTIN_SOURCE
        return JSSourceService.shared.hasOfficialAccountCapability ? allCases : [.history, .follows]
        #else
        return allCases
        #endif
    }

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .history: return "最近观看"
        case .follows: return "点赞剧集"
        case .liked: return "点赞视频"
        case .anchors: return "关注主播"
        case .reservations: return "我的预约"
        }
    }
}
