#include "core/sync/CloudSyncMerger.hpp"

#include <algorithm>
#include <map>
#include <set>

namespace thl {

namespace {

constexpr int64_t kTombstoneTtlMs = 30LL * 24 * 60 * 60 * 1000;

std::vector<std::string> normalizeIds(const std::vector<std::string>& items) {
    std::vector<std::string> out;
    std::set<std::string> seen;
    for (const auto& id : items) {
        if (!id.empty() && seen.insert(id).second) out.push_back(id);
    }
    return out;
}

std::map<std::string, int64_t> mergeTombstones(const std::map<std::string, int64_t>& a,
                                               const std::map<std::string, int64_t>& b,
                                               int64_t nowMs) {
    int64_t cutoff = nowMs - kTombstoneTtlMs;
    std::map<std::string, int64_t> out;
    for (const auto& kv : a) {
        if (!kv.first.empty() && kv.second > cutoff) out[kv.first] = kv.second;
    }
    for (const auto& kv : b) {
        if (!kv.first.empty() && kv.second > cutoff) {
            auto it = out.find(kv.first);
            if (it == out.end() || kv.second > it->second) out[kv.first] = kv.second;
        }
    }
    return out;
}

}

SyncSnapshotPayload CloudSyncMerger::merge(const SyncSnapshotPayload& local,
                                           const SyncSnapshotPayload* remote,
                                           const SyncSnapshotPayload* base,
                                           int64_t nowMs) {
    SyncSnapshotPayload emptyRemote;
    const SyncSnapshotPayload& rem = remote ? *remote : emptyRemote;

    auto delFollows = mergeTombstones(local.deletedFollows, rem.deletedFollows, nowMs);
    auto delHistory = mergeTombstones(local.deletedHistory, rem.deletedHistory, nowMs);

    auto localFollows = normalizeIds(local.follows);
    auto remFollows = normalizeIds(rem.follows);
    std::set<std::string> localSet(localFollows.begin(), localFollows.end());
    std::set<std::string> remSet(remFollows.begin(), remFollows.end());
    std::set<std::string> baseSet;
    if (base) {
        auto baseList = normalizeIds(base->follows);
        baseSet.insert(baseList.begin(), baseList.end());
    }
    int64_t localTs = local.meta.updatedAtMs > 0 ? local.meta.updatedAtMs : nowMs;
    int64_t remTs = rem.meta.updatedAtMs > 0 ? rem.meta.updatedAtMs : nowMs;

    if (base) {
        for (const auto& id : baseSet) {
            if (!localSet.count(id) && !delFollows.count(id)) delFollows[id] = localTs;
            if (remote && !remSet.count(id) && !delFollows.count(id)) delFollows[id] = remTs;
        }
    }

    std::vector<std::string> combined = localFollows;
    combined.insert(combined.end(), remFollows.begin(), remFollows.end());
    combined = normalizeIds(combined);

    std::vector<std::string> survivingFollows;
    for (const auto& id : combined) {
        auto dit = delFollows.find(id);
        if (dit != delFollows.end()) {
            bool localAlive = localSet.count(id) && localTs > dit->second;
            bool remAlive = remSet.count(id) && remTs > dit->second;
            if (!localAlive && !remAlive) continue;
            delFollows.erase(dit);
        }
        survivingFollows.push_back(id);
    }

    std::map<std::string, WatchHistoryItem> histMap;
    auto insertHist = [&](const WatchHistoryItem& h) {
        if (h.dramaId.empty()) return;
        auto dit = delHistory.find(h.dramaId);
        if (dit != delHistory.end() && h.updatedAtMs <= dit->second) return;
        if (dit != delHistory.end()) delHistory.erase(dit);
        auto it = histMap.find(h.dramaId);
        if (it == histMap.end() || h.updatedAtMs > it->second.updatedAtMs) {
            histMap[h.dramaId] = h;
        }
    };
    for (const auto& h : local.history) insertHist(h);
    for (const auto& h : rem.history) insertHist(h);
    std::vector<WatchHistoryItem> mergedHistory;
    mergedHistory.reserve(histMap.size());
    for (const auto& kv : histMap) mergedHistory.push_back(kv.second);
    std::sort(mergedHistory.begin(), mergedHistory.end(),
              [](const WatchHistoryItem& a, const WatchHistoryItem& b) { return a.updatedAtMs > b.updatedAtMs; });

    std::map<std::string, DramaItem> dramaMap;
    for (const auto& d : rem.dramas) {
        if (!d.id.empty()) dramaMap[d.id] = d;
    }
    for (const auto& d : local.dramas) {
        if (!d.id.empty()) dramaMap[d.id] = d;
    }
    std::vector<DramaItem> mergedDramas;
    mergedDramas.reserve(dramaMap.size());
    for (const auto& kv : dramaMap) mergedDramas.push_back(kv.second);

    SyncSnapshotPayload out;
    out.format = WebDavPayloadCodec::kFormat;
    out.version = WebDavPayloadCodec::kVersion;
    out.dramas = mergedDramas;
    out.history = mergedHistory;
    out.follows = survivingFollows;
    out.deletedFollows = delFollows;
    out.deletedHistory = delHistory;
    out.settings = (rem.settings.updatedAt > local.settings.updatedAt) ? rem.settings : local.settings;
    out.meta.device = "Nintendo Switch";
    out.meta.updatedAtMs = nowMs;
    return out;
}

}
