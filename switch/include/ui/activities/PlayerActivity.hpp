#pragma once

#include <string>

#include "core/player/DanmakuEngine.hpp"
#include "models/Drama.hpp"
#include "models/Episode.hpp"
#include "ui/components/DanmakuOverlay.hpp"

#ifdef THL_HAVE_BOREALIS
#include <borealis.hpp>
#endif

namespace thl {

#ifdef THL_HAVE_BOREALIS
class PlayerActivity : public brls::Activity {
public:
    PlayerActivity(DramaDetail detail, int startEpisode);
    ~PlayerActivity() override;
    brls::View* createContentView() override;

private:
    void playEpisode(int episodeIndex);
    void saveProgress();
    void cycleSpeed();
    void cycleQuality();
    void cycleFillMode();
    void updateHudText();

    DramaDetail detail_;
    int currentEpisode_ = 1;
    int currentQuality_ = 1080;
    size_t fillModeIndex_ = 0;
    bool hudVisible_ = true;
    DanmakuEngine danmaku_;
    DanmakuOverlay* danmakuOverlay_ = nullptr;
    brls::Box* hudBox_ = nullptr;
    brls::Label* titleLabel_ = nullptr;
    brls::Label* statusLabel_ = nullptr;
    brls::Label* timeLabel_ = nullptr;
    PlayResult currentPlay_;
};
#else
class PlayerActivity {
public:
    PlayerActivity(DramaDetail, int) {}
};
#endif

}
