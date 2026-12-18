import Foundation

public struct WatchEntry: Identifiable, Hashable, Codable {
    public var id: String { drama.id }
    public let drama: Drama
    public let episode: Int
    public let position: Double
    public let duration: Double
    public let updatedAt: Date

    public init(drama: Drama, episode: Int, position: Double, duration: Double, updatedAt: Date = Date()) {
        self.drama = drama
        self.episode = episode
        self.position = position
        self.duration = duration
        self.updatedAt = updatedAt
    }

    public var finished: Bool {
        duration > 1 && position >= duration - 1
    }

    public var progressPercent: Double {
        guard duration > 0 else { return 0 }
        return min(max(position / duration, 0), 1.0)
    }

    public var progressLabel: String {
        progressLabel(relativeTo: Date())
    }

    public func formattedWatchTime(
        relativeTo now: Date = Date(),
        calendar: Calendar = .current
    ) -> String? {
        guard updatedAt.timeIntervalSince1970 > 0 else { return nil }
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: updatedAt)
        guard let year = comps.year,
              let month = comps.month,
              let day = comps.day,
              let hour = comps.hour,
              let minute = comps.minute else { return nil }
        let timeText = String(format: "%02d:%02d", hour, minute)
        if calendar.isDate(updatedAt, inSameDayAs: now) {
            return "今天 \(timeText)"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(updatedAt, inSameDayAs: yesterday) {
            return "昨天 \(timeText)"
        }
        if year == calendar.component(.year, from: now) {
            return String(format: "%02d-%02d %@", month, day, timeText)
        }
        return String(format: "%02d-%02d-%02d %@", year % 100, month, day, timeText)
    }

    public func progressLabel(
        relativeTo now: Date,
        calendar: Calendar = .current
    ) -> String {
        let ep = episode > 0 ? "第 \(episode) 集" : ""
        if let watchTime = formattedWatchTime(relativeTo: now, calendar: calendar) {
            return ep.isEmpty ? watchTime : "\(ep) · \(watchTime)"
        }
        let pct = Int(progressPercent * 100)
        let status = finished ? "已播完" : "看到 \(pct)%"
        return ep.isEmpty ? status : "\(ep) · \(status)"
    }
}
