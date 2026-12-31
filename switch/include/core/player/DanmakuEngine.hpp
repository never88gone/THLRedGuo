#pragma once

#include <cstdint>
#include <mutex>
#include <string>
#include <vector>

#include "models/Episode.hpp"

namespace thl {

struct ActiveDanmaku {
    std::string text;
    std::string color;
    int track = 0;
    float progress = 0.0f;
    int64_t startMs = 0;
    int64_t durationMs = 7000;
};

class DanmakuEngine {
public:
    static constexpr int kMaxTracks = 8;

    void reset(const std::string& danmakuId);
    void loadWindowAsync(int64_t positionMs);
    std::vector<ActiveDanmaku> activeAt(int64_t positionMs);
    void setEnabled(bool enabled) { enabled_ = enabled; }
    bool isEnabled() const { return enabled_; }

private:
    mutable std::mutex mutex_;
    std::string danmakuId_;
    bool enabled_ = true;
    int64_t loadedUntilMs_ = 0;
    bool fetching_ = false;
    std::vector<DanmakuItem> items_;
    std::vector<ActiveDanmaku> active_;
    int64_t trackFreeAt_[kMaxTracks] = {0};
};

}
