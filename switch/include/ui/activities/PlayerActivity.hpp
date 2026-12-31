#pragma once

#include <atomic>
#include <memory>
#include <string>

#include "core/player/DanmakuEngine.hpp"
#include "models/Drama.hpp"
#include "models/Episode.hpp"
#include "ui/components/DanmakuOverlay.hpp"
#include "ui/components/VideoSurface.hpp"

#ifdef THL_HAVE_BOREALIS
#include <borealis.hpp>
#endif

namespace thl {

#ifdef THL_HAVE_BOREALIS
class PlayerActivity : public brls::Activity {
public:
    PlayerActivity(DramaDetail detail, int startEpisode, std::string directLocalFile = "");
    ~PlayerActivity() override;
    brls::View* createContentView() override;

private:
    void playEpisode(int episodeIndex);
    void refreshSidePanel();
    void saveProgress();
    void cycleSpeed();
    void cycleQuality();
    void cycleFillMode();
    void toggleFullscreen();
    void updateHudText();
    void onFrameTick();

    DramaDetail detail_;
    int currentEpisode_ = 1;
    std::string directLocalFile_;
    int currentQuality_ = 1080;
    size_t fillModeIndex_ = 0;
    int epPage_ = 0;
    bool reverseOrder_ = false;
    bool fullscreen_ = false;
    bool hudVisible_ = true;

    DanmakuEngine danmaku_;
    VideoSurface* videoSurface_ = nullptr;
    DanmakuOverlay* danmakuOverlay_ = nullptr;
    brls::Box* topBar_ = nullptr;
    brls::Box* sidePanel_ = nullptr;
    brls::Box* hudBox_ = nullptr;
    brls::Box* progressFill_ = nullptr;
    brls::Box* progressThumb_ = nullptr;
    brls::Box* progressTrack_ = nullptr;
    brls::Label* titleLabel_ = nullptr;
    brls::Label* overlayTitle_ = nullptr;
    brls::Label* statusLabel_ = nullptr;
    brls::Label* curTimeLabel_ = nullptr;
    brls::Label* durTimeLabel_ = nullptr;
    brls::Button* playPauseBtn_ = nullptr;
    brls::Button* danmakuBtn_ = nullptr;
    brls::Button* speedBtn_ = nullptr;
    brls::Button* qualityBtn_ = nullptr;
    brls::Button* fillBtn_ = nullptr;
    brls::Button* fullscreenBtn_ = nullptr;
    brls::Box* seasonRow_ = nullptr;
    brls::Box* epGridBox_ = nullptr;
    brls::Label* epHeaderLabel_ = nullptr;
    brls::Label* epRangeLabel_ = nullptr;

    std::shared_ptr<std::atomic<bool>> alive_ = std::make_shared<std::atomic<bool>>(true);
    std::shared_ptr<std::atomic<int>> requestGen_ = std::make_shared<std::atomic<int>>(0);
    brls::RepeatingTimer tickTimer_;
    PlayResult currentPlay_;
};
#else
class PlayerActivity {
public:
    PlayerActivity(DramaDetail, int, std::string = "") {}
};
#endif

}
