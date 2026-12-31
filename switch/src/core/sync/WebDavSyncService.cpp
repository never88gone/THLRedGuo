#include "core/sync/WebDavSyncService.hpp"

#include <nlohmann/json.hpp>

#include "core/log/RuntimeLogger.hpp"
#include "core/storage/LocalStore.hpp"
#include "core/storage/StoragePaths.hpp"
#include "core/sync/CloudSyncMerger.hpp"
#include "core/sync/WebDavPayloadCodec.hpp"

using json = nlohmann::json;

namespace thl {

WebDavSyncService& WebDavSyncService::instance() {
    static WebDavSyncService inst;
    return inst;
}

WebDavConfig WebDavSyncService::loadConfig() const {
    WebDavConfig cfg;
    std::string raw = StoragePaths::readTextFile(StoragePaths::instance().webdavFile());
    if (raw.empty()) return cfg;
    json j = json::parse(raw, nullptr, false);
    if (j.is_discarded() || !j.is_object()) return cfg;
    cfg.serverUrl = j.value("serverUrl", "");
    cfg.username = j.value("username", "");
    cfg.password = j.value("password", "");
    cfg.remotePath = j.value("remotePath", "thl_redlook_sync.json");
    cfg.encryptionPassword = j.value("encryptionPassword", "");
    return cfg;
}

bool WebDavSyncService::saveConfig(const WebDavConfig& config) const {
    json j = {
        {"serverUrl", config.serverUrl},
        {"username", config.username},
        {"password", config.password},
        {"remotePath", config.remotePath},
        {"encryptionPassword", config.encryptionPassword}
    };
    return StoragePaths::writeTextFile(StoragePaths::instance().webdavFile(), j.dump(2));
}

bool WebDavSyncService::testConnection(const WebDavConfig& config, std::string* errorOut) const {
    WebDavClient client;
    return client.testConnection(config, errorOut);
}

WebDavSyncResult WebDavSyncService::syncNow(const WebDavConfig& config) const {
    WebDavSyncResult res;
    if (config.serverUrl.empty()) {
        res.message = "请先填写 WebDAV 服务器地址";
        return res;
    }

    auto& store = LocalStore::instance();
    auto prefs = store.preferences();
    SyncSnapshotPayload localSnap;
    localSnap.dramas = store.savedDramas();
    localSnap.follows = store.follows();
    localSnap.history = store.history();
    localSnap.deletedFollows = store.deletedFollows();
    localSnap.deletedHistory = store.deletedHistory();
    localSnap.settings = {
        prefs.activeSource, prefs.danmakuEnabled, prefs.playbackSpeed,
        prefs.preferredQuality, prefs.autoAdvance, prefs.verticalEpisodeSwipe,
        prefs.quietEpisodeAdvance, prefs.updatedAtMs
    };
    localSnap.meta = {"Nintendo Switch", RuntimeLogger::nowMs()};

    WebDavClient client;
    std::string remoteText;
    bool notFound = false;
    std::string err;
    if (!client.getRemoteText(config, remoteText, notFound, &err)) {
        res.message = err;
        return res;
    }

    SyncSnapshotPayload remoteSnap;
    const SyncSnapshotPayload* remotePtr = nullptr;
    if (!notFound && !remoteText.empty()) {
        if (!WebDavPayloadCodec::decodeSnapshot(remoteText, config.encryptionPassword, remoteSnap, &err)) {
            res.message = err;
            return res;
        }
        remotePtr = &remoteSnap;
    }

    SyncSnapshotPayload baseSnap;
    const SyncSnapshotPayload* basePtr = nullptr;
    std::string baseRaw = StoragePaths::readTextFile(StoragePaths::instance().webdavBaseFile());
    if (!baseRaw.empty() && WebDavPayloadCodec::decodeSnapshot(baseRaw, "", baseSnap, nullptr)) {
        basePtr = &baseSnap;
    }

    SyncSnapshotPayload merged = CloudSyncMerger::merge(localSnap, remotePtr, basePtr, RuntimeLogger::nowMs());
    std::string encoded = WebDavPayloadCodec::encodeSnapshot(merged, config.encryptionPassword, &err);
    if (encoded.empty()) {
        res.message = err.empty() ? "编码同步快照失败" : err;
        return res;
    }
    if (!client.putRemoteText(config, encoded, &err)) {
        res.message = err;
        return res;
    }

    for (const auto& d : merged.dramas) store.upsertDrama(d);
    store.setFollowsRaw(merged.follows);
    store.setHistoryRaw(merged.history);
    store.setTombstones(merged.deletedFollows, merged.deletedHistory);

    prefs.danmakuEnabled = merged.settings.danmaku;
    prefs.playbackSpeed = merged.settings.speed;
    prefs.preferredQuality = merged.settings.quality;
    prefs.autoAdvance = merged.settings.autoAdvance;
    prefs.verticalEpisodeSwipe = merged.settings.verticalEpisodeSwipe;
    prefs.quietEpisodeAdvance = merged.settings.quietEpisodeAdvance;
    store.setPreferences(prefs);

    std::string basePlain = WebDavPayloadCodec::encodeSnapshot(merged, "", nullptr);
    StoragePaths::writeTextFile(StoragePaths::instance().webdavBaseFile(), basePlain);

    res.ok = true;
    res.followsCount = static_cast<int>(merged.follows.size());
    res.historyCount = static_cast<int>(merged.history.size());
    res.message = "同步完成：收藏 " + std::to_string(res.followsCount) + " 条，历史 " + std::to_string(res.historyCount) + " 条";
    RuntimeLogger::instance().info("WebDavSync", res.message);
    return res;
}

}
