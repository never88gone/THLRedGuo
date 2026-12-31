#include "core/player/DanmakuEngine.hpp"

#include <algorithm>
#include <thread>

#include "core/engine/CoreEngine.hpp"

namespace thl {

void DanmakuEngine::reset(const std::string& danmakuId) {
    std::lock_guard<std::mutex> lock(mutex_);
    danmakuId_ = danmakuId;
    loadedUntilMs_ = 0;
    fetching_ = false;
    items_.clear();
    active_.clear();
    for (int i = 0; i < kMaxTracks; ++i) trackFreeAt_[i] = 0;
}

void DanmakuEngine::loadWindowAsync(int64_t positionMs) {
    if (!enabled_) return;
    std::string id;
    int64_t startMs = 0;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        if (danmakuId_.empty() || fetching_) return;
        if (positionMs + 15000 < loadedUntilMs_) return;
        fetching_ = true;
        id = danmakuId_;
        startMs = std::max<int64_t>(loadedUntilMs_, positionMs);
    }
    std::thread([this, id, startMs]() {
        DanmakuPageResult page = CoreEngine::instance().getDanmaku(id, startMs, 60000);
        std::lock_guard<std::mutex> lock(mutex_);
        if (danmakuId_ == id) {
            for (const auto& d : page.items) items_.push_back(d);
            loadedUntilMs_ = std::max(loadedUntilMs_, page.nextMs > startMs ? page.nextMs : (startMs + 60000));
            std::sort(items_.begin(), items_.end(),
                      [](const DanmakuItem& a, const DanmakuItem& b) { return a.offsetMs < b.offsetMs; });
        }
        fetching_ = false;
    }).detach();
}

std::vector<ActiveDanmaku> DanmakuEngine::activeAt(int64_t positionMs) {
    if (!enabled_) return {};
    std::lock_guard<std::mutex> lock(mutex_);

    active_.erase(std::remove_if(active_.begin(), active_.end(),
                                 [&](const ActiveDanmaku& a) {
                                     return positionMs > a.startMs + a.durationMs || positionMs < a.startMs - 500;
                                 }),
                  active_.end());

    while (!items_.empty() && items_.front().offsetMs <= positionMs) {
        DanmakuItem item = items_.front();
        items_.erase(items_.begin());
        if (positionMs - item.offsetMs > 1500) continue;

        int chosenTrack = -1;
        for (int t = 0; t < kMaxTracks; ++t) {
            if (trackFreeAt_[t] <= positionMs) {
                chosenTrack = t;
                break;
            }
        }
        if (chosenTrack < 0) continue;
        ActiveDanmaku ad;
        ad.text = item.text;
        ad.color = item.color.empty() ? "#FFFFFF" : item.color;
        ad.track = chosenTrack;
        ad.startMs = positionMs;
        ad.durationMs = 7000;
        ad.progress = 0.0f;
        trackFreeAt_[chosenTrack] = positionMs + 2200;
        active_.push_back(ad);
    }

    std::vector<ActiveDanmaku> out = active_;
    for (auto& ad : out) {
        ad.progress = static_cast<float>(positionMs - ad.startMs) / static_cast<float>(ad.durationMs);
        ad.progress = std::max(0.0f, std::min(1.0f, ad.progress));
    }
    return out;
}

}
