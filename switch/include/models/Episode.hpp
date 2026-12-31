#pragma once

#include <cstdint>
#include <map>
#include <string>
#include <vector>

namespace thl {

struct PlayResult {
    std::string url;
    std::map<std::string, std::string> headers;
    int parse = 0;
    std::string decryptionKey;
    int64_t mediaBytes = 0;
    std::string mimeType;
    int quality = 1080;
    std::vector<int> qualities;
    int64_t expiresAt = 0;
    std::string episodeId;
    std::string danmakuId;
    std::string error;
    bool isEncrypted() const { return decryptionKey.size() == 32; }
};

struct DanmakuItem {
    std::string id;
    std::string text;
    int64_t offsetMs = 0;
    std::string color;
    int mode = 0;
    int likes = 0;
};

struct DanmakuPageResult {
    std::string episodeId;
    int64_t startMs = 0;
    int64_t nextMs = 0;
    std::vector<DanmakuItem> items;
};

}
