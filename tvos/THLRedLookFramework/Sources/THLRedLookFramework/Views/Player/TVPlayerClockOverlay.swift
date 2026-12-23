import SwiftUI
import UIKit

public struct TVPlayerClockOverlay: View {
    private static let defaultFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    @State private var clockResetToken = UUID()
    private let fixedDate: Date?

    public init(fixedDate: Date? = nil) {
        self.fixedDate = fixedDate
    }

    public static func formattedTime(
        for date: Date,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> String {
        if timeZone == .autoupdatingCurrent {
            defaultFormatter.timeZone = .autoupdatingCurrent
            return defaultFormatter.string(from: date)
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private static func currentMinuteFloor(from date: Date = Date()) -> Date {
        let calendar = Calendar.current
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return calendar.date(from: components) ?? date
    }

    public var body: some View {
        Group {
            if let fixedDate {
                clockBadge(for: fixedDate)
            } else {
                TimelineView(.periodic(from: Self.currentMinuteFloor(), by: 60)) { context in
                    clockBadge(for: context.date)
                }
                .id(clockResetToken)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            clockResetToken = UUID()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemClockDidChange)) { _ in
            clockResetToken = UUID()
        }
    }

    private func clockBadge(for date: Date) -> some View {
        let timeText = Self.formattedTime(for: date)
        return VStack {
            HStack(spacing: 10) {
                Image(systemName: "clock")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(TVColors.white.opacity(0.9))
                Text(timeText)
                    .font(.system(size: 24, weight: .semibold).monospacedDigit())
                    .foregroundColor(TVColors.white)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 10)
            .background(Capsule().fill(TVColors.black.opacity(0.56)))
            .overlay(Capsule().stroke(TVColors.white.opacity(0.18), lineWidth: 1))
            .shadow(color: TVColors.black.opacity(0.45), radius: 8, y: 3)
            .padding(.top, 38)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("当前时间 \(timeText)")
            .accessibilityIdentifier("player.clock")

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
