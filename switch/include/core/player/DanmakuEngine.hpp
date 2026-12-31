#pragma once

#include <cstdint>
#include <memory>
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
    struct State {
        mutable std::mutex mutex;
        std::string danmakuId;
        int64_t loadedUntilMs = 0;
        bool fetching = false;
        std::vector<DanmakuItem> items;
        std::vector<ActiveDanmaku> active;
        int64_t trackFreeAt[kMaxTracks] = {0};
    };

    std::shared_ptr<State> state_ = std::make_shared<State>();
    bool enabled_ = true;
};

}
