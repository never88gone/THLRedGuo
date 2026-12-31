#include "ui/components/VideoSurface.hpp"

#include "core/player/MpvPlayer.hpp"

#if defined(THL_HAVE_BOREALIS) && defined(BOREALIS_USE_OPENGL)
#include <glad/glad.h>
#define NANOVG_GL3 1
#include <nanovg_gl.h>
#if defined(__GLFW__)
#include <GLFW/glfw3.h>
#endif
#endif

namespace thl {

#ifdef THL_HAVE_BOREALIS
namespace {

void* resolveGlProc(void*, const char* name) {
#if defined(__GLFW__)
    return reinterpret_cast<void*>(glfwGetProcAddress(name));
#else
    (void)name;
    return nullptr;
#endif
}

}

VideoSurface::VideoSurface() {
    setFocusable(false);
}

VideoSurface::~VideoSurface() {
    if (nvgImage_ > 0) {
        NVGcontext* vg = brls::Application::getNVGContext();
        if (vg) nvgDeleteImage(vg, nvgImage_);
        nvgImage_ = 0;
    }
}

void VideoSurface::draw(NVGcontext* vg, float x, float y, float width, float height, brls::Style, brls::FrameContext*) {
    if (width <= 0 || height <= 0) return;

    nvgBeginPath(vg);
    nvgRect(vg, x, y, width, height);
    nvgFillColor(vg, nvgRGBA(0, 0, 0, 255));
    nvgFill(vg);

#if defined(BOREALIS_USE_OPENGL)
    if (!MpvPlayer::instance().hasRenderContext()) {
        MpvPlayer::instance().initRenderContext(resolveGlProc, nullptr);
    }
    int texW = static_cast<int>(width);
    int texH = static_cast<int>(height);
    unsigned int tex = MpvPlayer::instance().renderToTexture(texW, texH);
    if (tex != 0 && MpvPlayer::instance().hasVideoFrame()) {
        if (nvgImage_ == 0 || lastTex_ != tex || lastW_ != texW || lastH_ != texH) {
            if (nvgImage_ > 0) nvgDeleteImage(vg, nvgImage_);
            nvgImage_ = nvglCreateImageFromHandleGL3(vg, tex, texW, texH, 0);
            lastTex_ = tex;
            lastW_ = texW;
            lastH_ = texH;
        }
        if (nvgImage_ > 0) {
            NVGpaint paint = nvgImagePattern(vg, x, y, width, height, 0.0f, nvgImage_, 1.0f);
            nvgBeginPath(vg);
            nvgRect(vg, x, y, width, height);
            nvgFillPaint(vg, paint);
            nvgFill(vg);
        }
    }
#endif
}
#endif

}
