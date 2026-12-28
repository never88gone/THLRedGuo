import Foundation

final class HttpTraceHolder: @unchecked Sendable {
    private let lock = NSLock()
    private var _url = ""
    private var _method = "GET"
    private var _status = 0
    private var _logId = ""
    private var _snippet = ""
    private var _tabsSummary = ""
    private var _guestCreatedAt: TimeInterval = 0
    private var _guestJSON = ""
    private var _resolvedModelDevice: [String: String]?

    func record(url: String, method: String, status: Int, logId: String, snippet: String, tabsSummary: String) {
        lock.lock()
        defer { lock.unlock() }
        _url = url
        _method = method
        _status = status
        _logId = logId
        _snippet = snippet
        _tabsSummary = tabsSummary
    }

    func recordGuest(json: String, createdAt: TimeInterval) {
        lock.withLock {
            _guestJSON = json
            _guestCreatedAt = createdAt
        }
    }

    func recordResolvedModelDevice(_ device: [String: String]?) {
        lock.withLock {
            _resolvedModelDevice = device
        }
    }

    var resolvedModelDevice: [String: String]? {
        lock.withLock { _resolvedModelDevice }
    }

    var guestSnapshot: (json: String, createdAt: TimeInterval) {
        lock.withLock { (_guestJSON, _guestCreatedAt) }
    }

    var snapshot: (url: String, method: String, status: Int, logId: String, snippet: String, tabsSummary: String) {
        lock.lock()
        defer { lock.unlock() }
        return (_url, _method, _status, _logId, _snippet, _tabsSummary)
    }
}

final class HongguoAccountPlaybackDeviceCache: @unchecked Sendable {
    static let shared = HongguoAccountPlaybackDeviceCache()
    private let lock = NSLock()
    private var entries: [String: [String: String]] = [:]

    private func cacheKey(accountId: String, revision: UInt64) -> String {
        "\(accountId)#\(revision)"
    }

    func device(accountId: String, revision: UInt64) -> [String: String]? {
        guard !accountId.isEmpty else { return nil }
        return lock.withLock { entries[cacheKey(accountId: accountId, revision: revision)] }
    }

    func save(_ device: [String: String], accountId: String, revision: UInt64) {
        guard !accountId.isEmpty else { return }
        let filtered = device.filter { ["iid", "device_id", "cdid"].contains($0.key) && !$0.value.isEmpty }
        guard SavedGuestSession.validDevice(filtered) else { return }
        lock.withLock {
            entries[cacheKey(accountId: accountId, revision: revision)] = filtered
        }
    }

    func clear(accountId: String, revision: UInt64) {
        guard !accountId.isEmpty else { return }
        lock.withLock {
            entries.removeValue(forKey: cacheKey(accountId: accountId, revision: revision))
        }
    }

    func clearAll() {
        lock.withLock {
            entries.removeAll()
        }
    }
}
