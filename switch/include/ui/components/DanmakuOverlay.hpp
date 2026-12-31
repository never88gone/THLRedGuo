#pragma once

#include "core/player/DanmakuEngine.hpp"

#ifdef THL_HAVE_BOREALIS
#include <borealis.hpp>
#endif

namespace thl {

#ifdef THL_HAVE_BOREALIS
class DanmakuOverlay : public brls::View {
public:
    DanmakuOverlay();
    void updateItems(const std::vector<ActiveDanmaku>& items);
    void draw(NVGcontext* vg, float x, float y, float width, float height, brls::Style style, brls::FrameContext* ctx) override;

private:
    std::vector<ActiveDanmaku> items_;
};
#else
class DanmakuOverlay {
public:
    void updateItems(const std::vector<ActiveDanmaku>&) {}
};
#endif

}
