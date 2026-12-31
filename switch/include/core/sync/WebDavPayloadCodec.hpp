#pragma once

#include <cstdint>
#include <map>
#include <string>
#include <vector>

#include "core/storage/LocalStore.hpp"
#include "models/Drama.hpp"

namespace thl {

struct SyncSettingsPayload {
    std::string source = "hongguo";
    bool danmaku = true;
    float speed = 1.0f;
    int quality = 1080;
    bool autoAdvance = true;
    bool verticalEpisodeSwipe = true;
    bool quietEpisodeAdvance = false;
    int64_t updatedAt = 0;
};

struct SyncMetaPayload {
    std::string device = "Nintendo Switch";
    int64_t updatedAtMs = 0;
};

struct SyncSnapshotPayload {
    std::string format = "thl_webdav_sync";
    int version = 1;
    bool encrypted = false;
    std::vector<WatchHistoryItem> history;
    std::vector<DramaItem> dramas;
    std::vector<std::string> follows;
    std::map<std::string, int64_t> deletedFollows;
    std::map<std::string, int64_t> deletedHistory;
    SyncSettingsPayload settings;
    SyncMetaPayload meta;
};

class WebDavPayloadCodec {
public:
    static constexpr const char* kFormat = "thl_webdav_sync";
    static constexpr int kVersion = 1;
    static constexpr int kPbkdf2Iterations = 100000;

    static bool isEncryptedEnvelope(const std::string& rawText);
    static std::string encodeSnapshot(const SyncSnapshotPayload& snapshot,
                                      const std::string& encryptionPassword,
                                      std::string* errorOut = nullptr);
    static bool decodeSnapshot(const std::string& rawText,
                               const std::string& encryptionPassword,
                               SyncSnapshotPayload& out,
                               std::string* errorOut = nullptr);
};

}
