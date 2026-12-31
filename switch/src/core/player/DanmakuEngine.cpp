#include "core/player/DanmakuEngine.hpp"

#include <algorithm>
#include <thread>

#include "core/engine/CoreEngine.hpp"

namespace thl {

void DanmakuEngine::reset(const std::string& danmakuId) {
    std::lock_guard<std::mutex> lock(state_->mutex);
    state_->danmakuId = danmakuId;
    state_->loadedUntilMs = 0;
    state_->fetching = false;
    state_->items.clear();
    state_->active.clear();
    for (int i = 0; i < kMaxTracks; ++i) state_->trackFreeAt[i] = 0;
}

void DanmakuEngine::loadWindowAsync(int64_t positionMs) {
    if (!enabled_) return;
    auto st = state_;
    std::string id;
    int64_t startMs = 0;
    {
        std::lock_guard<std::mutex> lock(st->mutex);
        if (st->danmakuId.empty() || st->fetching) return;
        if (positionMs + 15000 < st->loadedUntilMs) return;
        st->fetching = true;
        id = st->danmakuId;
        startMs = std::max<int64_t>(st->loadedUntilMs, positionMs);
    }
    std::thread([st, id, startMs]() {
        DanmakuPageResult page = CoreEngine::instance().getDanmaku(id, startMs, 60000);
        std::lock_guard<std::mutex> lock(st->mutex);
        if (st->danmakuId == id) {
            for (const auto& d : page.items) st->items.push_back(d);
            st->loadedUntilMs = std::max(st->loadedUntilMs, page.nextMs > startMs ? page.nextMs : (startMs + 60000));
            std::sort(st->items.begin(), st->items.end(),
                      [](const DanmakuItem& a, const DanmakuItem& b) { return a.offsetMs < b.offsetMs; });
        }
        st->fetching = false;
    }).detach();
}

std::vector<ActiveDanmaku> DanmakuEngine::activeAt(int64_t positionMs) {
    if (!enabled_) return {};
    std::lock_guard<std::mutex> lock(state_->mutex);

    state_->active.erase(std::remove_if(state_->active.begin(), state_->active.end(),
                                        [&](const ActiveDanmaku& a) {
                                            return positionMs > a.startMs + a.durationMs || positionMs < a.startMs - 500;
                                        }),
                         state_->active.end());

    while (!state_->items.empty() && state_->items.front().offsetMs <= positionMs) {
        DanmakuItem item = state_->items.front();
        state_->items.erase(state_->items.begin());
        if (positionMs - item.offsetMs > 1500) continue;

        int chosenTrack = -1;
        for (int t = 0; t < kMaxTracks; ++t) {
            if (state_->trackFreeAt[t] <= positionMs) {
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
        state_->trackFreeAt[chosenTrack] = positionMs + 2200;
        state_->active.push_back(ad);
    }

    std::vector<ActiveDanmaku> out = state_->active;
    for (auto& ad : out) {
        ad.progress = static_cast<float>(positionMs - ad.startMs) / static_cast<float>(ad.durationMs);
        ad.progress = std::max(0.0f, std::min(1.0f, ad.progress));
    }
    return out;
}

}
