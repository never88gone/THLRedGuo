import Foundation

struct HongguoLikedVideo: Identifiable {
    let id: String
    let drama: Drama?
    let title: String
    let subtitle: String

    init?(row: [String: Any]) {
        guard let rawID = row["id"] as? String, let kind = row["kind"] as? String else { return nil }
        id = "\(kind):\(rawID)"
        title = row["title"] as? String ?? "点赞视频"
        subtitle = kind == "series" ? "已点赞合集" : (row["episode"] as? Int).map { "已点赞 · 第 \($0) 集" } ?? "已点赞视频"
        if let series = row["seriesId"] as? String, series.range(of: "^[1-9][0-9]{0,29}$", options: .regularExpression) != nil {
            drama = Drama(
                id: "hongguo:\(series)",
                sourceId: series,
                title: title,
                description: row["description"] as? String ?? "",
                cover: row["cover"] as? String ?? "",
                episodes: row["episodes"] as? Int ?? 0
            )
        } else {
            drama = nil
        }
    }
}

struct HongguoSubscribeItem: Identifiable {
    let key: String
    let seriesId: String
    let itemId: String
    let title: String
    let subtitle: String
    let isOnline: Bool
    let subscribed: Bool
    let drama: Drama

    var id: String { key }

    var deleteIds: [String] {
        var result: [String] = []
        for candidate in [itemId, seriesId] where !candidate.isEmpty && !result.contains(candidate) {
            result.append(candidate)
        }
        return result
    }

    init?(row: [String: Any], isOnlineTab: Bool = false) {
        let parsedSeriesId = (row["id"] as? String ?? row["itemId"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !parsedSeriesId.isEmpty else { return nil }
        seriesId = parsedSeriesId
        let parsedItemId = (row["itemId"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        itemId = parsedItemId.isEmpty ? parsedSeriesId : parsedItemId
        let online = row["isOnline"] as? Bool ?? isOnlineTab
        isOnline = online
        subscribed = row["subscribed"] as? Bool ?? true
        key = "\(online ? "on" : "pre"):\(parsedSeriesId)"
        let rawTitle = (row["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        title = rawTitle.isEmpty ? "待上线短剧" : rawTitle
        let date = (row["onlineDate"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let heat = (row["heat"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let epCount = (row["episodes"] as? NSNumber)?.intValue ?? 0
        let rawSub = (row["subtitle"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !rawSub.isEmpty {
            subtitle = rawSub
        } else if online && epCount > 0 {
            subtitle = "已上线 · 全 \(epCount) 集"
        } else if !date.isEmpty {
            subtitle = date
        } else if !heat.isEmpty {
            subtitle = heat
        } else {
            subtitle = online ? "已上线" : "待上线"
        }
        let rawStatus = (row["releaseStatus"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let status = online ? (rawStatus.isEmpty ? "finished" : rawStatus) : (rawStatus.isEmpty ? "upcoming" : rawStatus)
        let desc = (row["description"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let cover = (row["cover"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let tags = row["tags"] as? [String] ?? []
        let rawContentType = (row["contentType"] as? NSNumber)?.intValue ?? 0
        let rawItemType = (row["itemType"] as? NSNumber)?.intValue ?? 0
        drama = Drama(
            id: "hongguo:\(parsedSeriesId)",
            source: "hongguo",
            sourceId: parsedSeriesId,
            title: title,
            description: desc,
            cover: cover,
            episodes: epCount,
            category: "新剧预约",
            heat: heat,
            onlineDate: date,
            tags: tags,
            releaseStatus: status,
            contentType: rawContentType > 0 ? rawContentType : nil,
            itemType: rawItemType > 0 ? rawItemType : nil
        )
    }
}
