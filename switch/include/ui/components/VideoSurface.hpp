#pragma once

#ifdef THL_HAVE_BOREALIS
#include <borealis.hpp>
#endif

namespace thl {

#ifdef THL_HAVE_BOREALIS
class VideoSurface : public brls::View {
public:
    VideoSurface();
    ~VideoSurface() override;
    void draw(NVGcontext* vg, float x, float y, float width, float height, brls::Style style, brls::FrameContext* ctx) override;

private:
    unsigned int lastTex_ = 0;
    int lastW_ = 0;
    int lastH_ = 0;
    int nvgImage_ = 0;
};
#else
class VideoSurface {};
#endif

}
