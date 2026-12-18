import Foundation

public struct RankingBoard: Identifiable, Hashable, Codable {
    public let id: String
    public let name: String
    public let description: String
    public let source: String

    public init(id: String, name: String, description: String, source: String = "hongguo") {
        self.id = id
        self.name = name
        self.description = description
        self.source = source
    }

    /// 判断榜单是否属于指定的数据源（严格过滤异构数据源类型）
    public func matches(source: String) -> Bool {
        let target = source.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !target.isEmpty else { return false }
        let currentBoardSource = self.source.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let currentBoardId = self.id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        
        if currentBoardSource == target {
            return true
        }
        if currentBoardId.hasPrefix("\(target)-") || currentBoardId.hasPrefix("\(target)_") {
            return true
        }
        return false
    }

    public var isAllowedOnTV: Bool {
        #if THL_APPSTORE_NO_BUILTIN_SOURCE
        return !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && source.lowercased() != "hongguo"
        #else
        return source.lowercased() == "hongguo" || id.lowercased().hasPrefix("hongguo")
        #endif
    }

    /// 过滤出适宜在 tvOS 呈现的榜单列表
    public static func filterForTV(_ boards: [RankingBoard]) -> [RankingBoard] {
        boards.filter { $0.isAllowedOnTV }
    }
}
