#pragma once

#include <atomic>
#include <memory>
#include <string>
#include <vector>

#include "core/player/DanmakuEngine.hpp"
#include "models/Drama.hpp"
#include "ui/components/DanmakuOverlay.hpp"
#include "ui/components/VideoSurface.hpp"

#ifdef THL_HAVE_BOREALIS
#include <borealis.hpp>
#endif

namespace thl {

#ifdef THL_HAVE_BOREALIS
class FeedTab : public brls::Box {
public:
    FeedTab();
    ~FeedTab() override;
    void loadFeed(bool reset);

private:
    void playCurrentItem();
    void nextItem();
    void prevItem();
    void onTick();

    VideoSurface* videoSurface_ = nullptr;
    DanmakuOverlay* danmakuOverlay_ = nullptr;
    brls::Label* titleLabel_ = nullptr;
    brls::Label* metaLabel_ = nullptr;
    brls::Label* introLabel_ = nullptr;
    brls::Label* statusLabel_ = nullptr;
    brls::Label* timeLabel_ = nullptr;
    brls::Button* favBtn_ = nullptr;
    brls::Button* playBtn_ = nullptr;
    brls::Button* danmakuBtn_ = nullptr;

    DanmakuEngine danmaku_;
    brls::RepeatingTimer timer_;
    std::vector<DramaItem> items_;
    DramaDetail currentDetail_;
    size_t currentIndex_ = 0;
    int page_ = 1;
    std::string session_;
    std::shared_ptr<std::atomic<bool>> alive_ = std::make_shared<std::atomic<bool>>(true);
    std::shared_ptr<std::atomic<int>> requestGen_ = std::make_shared<std::atomic<int>>(0);
};
#else
class FeedTab { public: void loadFeed(bool) {} };
#endif

}
