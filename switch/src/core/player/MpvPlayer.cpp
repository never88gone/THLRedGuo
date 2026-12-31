#include "core/player/MpvPlayer.hpp"

#include <algorithm>
#include <cstring>

#ifdef THL_HAVE_MPV
#include <mpv/client.h>
#include <mpv/render_gl.h>
#endif

#if defined(THL_HAVE_GL_RENDER)
#include <glad/glad.h>
#endif

#include "core/log/RuntimeLogger.hpp"

namespace thl {

namespace {

#ifdef THL_HAVE_MPV
void onMpvRenderUpdate(void* ctx) {
    auto* flag = static_cast<std::atomic<bool>*>(ctx);
    if (flag) flag->store(true);
}
#endif

}

MpvPlayer& MpvPlayer::instance() {
    static MpvPlayer inst;
    return inst;
}

MpvPlayer::~MpvPlayer() {
    destroy();
}

bool MpvPlayer::initialize() {
    std::lock_guard<std::mutex> lock(mutex_);
    if (initialized_) return true;
#ifdef THL_HAVE_MPV
    auto* handle = mpv_create();
    if (!handle) {
        lastError_ = "mpv_create failed";
        return false;
    }
    mpv_set_option_string(handle, "vo", "libmpv");
    mpv_set_option_string(handle, "hwdec", "auto-safe");
    mpv_set_option_string(handle, "cache", "yes");
    mpv_set_option_string(handle, "demuxer-max-bytes", "32MiB");
    mpv_set_option_string(handle, "demuxer-max-back-bytes", "8MiB");
    mpv_set_option_string(handle, "keep-open", "no");
    mpv_set_option_string(handle, "ytdl", "no");
    mpv_set_option_string(handle, "terminal", "no");
    mpv_set_option_string(handle, "audio-client-name", "THLRedLook");
    int rc = mpv_initialize(handle);
    if (rc < 0) {
        lastError_ = std::string("mpv_initialize failed: ") + mpv_error_string(rc);
        mpv_terminate_destroy(handle);
        return false;
    }
    mpv_observe_property(handle, 1, "time-pos", MPV_FORMAT_DOUBLE);
    mpv_observe_property(handle, 2, "duration", MPV_FORMAT_DOUBLE);
    mpv_observe_property(handle, 3, "pause", MPV_FORMAT_FLAG);
    mpv_observe_property(handle, 4, "paused-for-cache", MPV_FORMAT_FLAG);
    mpv_observe_property(handle, 5, "width", MPV_FORMAT_INT64);
    mpv_observe_property(handle, 6, "height", MPV_FORMAT_INT64);
    mpv_ = handle;
    initialized_ = true;
    lastError_.clear();
    RuntimeLogger::instance().info("MpvPlayer", "libmpv 硬件解码引擎初始化完成");
    return true;
#else
    lastError_ = "libmpv not linked";
    RuntimeLogger::instance().warn("MpvPlayer", "当前构建未链接 libmpv");
    return false;
#endif
}

bool MpvPlayer::initRenderContext(void* (*getProcAddress)(void*, const char*), void* procCtx) {
    if (!initialized_ && !initialize()) return false;
    std::lock_guard<std::mutex> lock(mutex_);
#if defined(THL_HAVE_MPV) && defined(THL_HAVE_GL_RENDER)
    if (renderCtx_) return true;
    if (!mpv_ || !getProcAddress) return false;
    mpv_opengl_init_params glInitParams{};
    glInitParams.get_proc_address = getProcAddress;
    glInitParams.get_proc_address_ctx = procCtx;

    int advanced = 0;
    mpv_render_param params[] = {
        {MPV_RENDER_PARAM_API_TYPE, const_cast<char*>(MPV_RENDER_API_TYPE_OPENGL)},
        {MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, &glInitParams},
        {MPV_RENDER_PARAM_ADVANCED_CONTROL, &advanced},
        {MPV_RENDER_PARAM_INVALID, nullptr}
    };
    mpv_render_context* rctx = nullptr;
    int rc = mpv_render_context_create(&rctx, static_cast<mpv_handle*>(mpv_), params);
    if (rc < 0) {
        lastError_ = std::string("mpv_render_context_create failed: ") + mpv_error_string(rc);
        RuntimeLogger::instance().error("MpvPlayer", lastError_);
        return false;
    }
    mpv_render_context_set_update_callback(rctx, onMpvRenderUpdate, &renderNeedsUpdate_);
    renderCtx_ = rctx;
    mpv_set_property_string(static_cast<mpv_handle*>(mpv_), "vid", "auto");
    RuntimeLogger::instance().info("MpvPlayer", "mpv_render_context OpenGL 渲染器已就绪");
    if (!pendingUrl_.empty()) {
        std::string url = std::move(pendingUrl_);
        auto headers = std::move(pendingHeaders_);
        int64_t pos = pendingStartMs_;
        pendingUrl_.clear();
        pendingHeaders_.clear();
        pendingStartMs_ = 0;
        loadLocked(url, headers, pos);
    }
    return true;
#else
    (void)getProcAddress;
    (void)procCtx;
    return false;
#endif
}

void MpvPlayer::ensureFboLocked(int width, int height) {
#if defined(THL_HAVE_GL_RENDER)
    if (width <= 0 || height <= 0) return;
    if (fbo_ != 0 && tex_ != 0 && fboWidth_ == width && fboHeight_ == height) return;
    destroyFboLocked();

    glGenTextures(1, &tex_);
    glBindTexture(GL_TEXTURE_2D, tex_);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, width, height, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);

    glGenFramebuffers(1, &fbo_);
    glBindFramebuffer(GL_FRAMEBUFFER, fbo_);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, tex_, 0);
    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    glBindTexture(GL_TEXTURE_2D, 0);

    fboWidth_ = width;
    fboHeight_ = height;
#else
    (void)width;
    (void)height;
#endif
}

void MpvPlayer::destroyFboLocked() {
#if defined(THL_HAVE_GL_RENDER)
    if (fbo_ != 0) {
        glDeleteFramebuffers(1, &fbo_);
        fbo_ = 0;
    }
    if (tex_ != 0) {
        glDeleteTextures(1, &tex_);
        tex_ = 0;
    }
#endif
    fboWidth_ = 0;
    fboHeight_ = 0;
}

void MpvPlayer::destroyRenderContext() {
    std::lock_guard<std::mutex> lock(mutex_);
#ifdef THL_HAVE_MPV
    if (renderCtx_) {
        mpv_render_context_set_update_callback(static_cast<mpv_render_context*>(renderCtx_), nullptr, nullptr);
        mpv_render_context_free(static_cast<mpv_render_context*>(renderCtx_));
        renderCtx_ = nullptr;
    }
#endif
    destroyFboLocked();
    hasFrame_ = false;
}

bool MpvPlayer::consumeRenderUpdate() {
    return renderNeedsUpdate_.exchange(false);
}

unsigned int MpvPlayer::renderToTexture(int width, int height) {
#if defined(THL_HAVE_MPV) && defined(THL_HAVE_GL_RENDER)
    std::lock_guard<std::mutex> lock(mutex_);
    if (!renderCtx_ || width <= 0 || height <= 0) return 0;

    bool sizeChanged = (width != fboWidth_ || height != fboHeight_);
    ensureFboLocked(width, height);
    if (fbo_ == 0 || tex_ == 0) return 0;

    auto* rctx = static_cast<mpv_render_context*>(renderCtx_);
    uint64_t flags = mpv_render_context_update(rctx);
    bool shouldRender = sizeChanged || renderNeedsUpdate_.exchange(false) || (flags & MPV_RENDER_UPDATE_FRAME) != 0 || !hasFrame_.load();
    if (!shouldRender) {
        return tex_;
    }

    GLint prevFbo = 0;
    GLint prevViewport[4] = {0, 0, 0, 0};
    GLint prevTex = 0;
    GLint prevProgram = 0;
    GLint prevVao = 0;
    GLint prevActiveTex = 0;
    GLboolean prevScissor = glIsEnabled(GL_SCISSOR_TEST);
    GLboolean prevDepth = glIsEnabled(GL_DEPTH_TEST);
    GLboolean prevBlend = glIsEnabled(GL_BLEND);
    glGetIntegerv(GL_FRAMEBUFFER_BINDING, &prevFbo);
    glGetIntegerv(GL_VIEWPORT, prevViewport);
    glGetIntegerv(GL_ACTIVE_TEXTURE, &prevActiveTex);
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &prevTex);
    glGetIntegerv(GL_CURRENT_PROGRAM, &prevProgram);
    glGetIntegerv(GL_VERTEX_ARRAY_BINDING, &prevVao);

    glDisable(GL_SCISSOR_TEST);
    glDisable(GL_DEPTH_TEST);
    glBindFramebuffer(GL_FRAMEBUFFER, fbo_);
    glViewport(0, 0, width, height);

    mpv_opengl_fbo mpfbo{};
    mpv_render_param params[] = {
        {MPV_RENDER_PARAM_OPENGL_FBO, &mpfbo},
        {MPV_RENDER_PARAM_INVALID, nullptr}
    };
    mpfbo.fbo = static_cast<int>(fbo_);
    mpfbo.w = width;
    mpfbo.h = height;
    mpfbo.internal_format = GL_RGBA8;
    mpv_render_context_render(rctx, params);
    hasFrame_ = true;

    glBindFramebuffer(GL_FRAMEBUFFER, static_cast<GLuint>(prevFbo));
    glViewport(prevViewport[0], prevViewport[1], prevViewport[2], prevViewport[3]);
    glUseProgram(static_cast<GLuint>(prevProgram));
    glBindVertexArray(static_cast<GLuint>(prevVao));
    glActiveTexture(static_cast<GLenum>(prevActiveTex));
    glBindTexture(GL_TEXTURE_2D, static_cast<GLuint>(prevTex));
    if (prevScissor) glEnable(GL_SCISSOR_TEST); else glDisable(GL_SCISSOR_TEST);
    if (prevDepth) glEnable(GL_DEPTH_TEST); else glDisable(GL_DEPTH_TEST);
    if (prevBlend) glEnable(GL_BLEND); else glDisable(GL_BLEND);

    return tex_;
#else
    (void)width;
    (void)height;
    return 0;
#endif
}

void MpvPlayer::destroy() {
    destroyRenderContext();
    std::lock_guard<std::mutex> lock(mutex_);
#ifdef THL_HAVE_MPV
    if (mpv_) {
        mpv_terminate_destroy(static_cast<mpv_handle*>(mpv_));
        mpv_ = nullptr;
    }
#endif
    initialized_ = false;
}

void MpvPlayer::load(const std::string& url,
                     const std::map<std::string, std::string>& headers,
                     int64_t startPositionMs) {
    if (!initialized_ && !initialize()) return;
    std::lock_guard<std::mutex> lock(mutex_);
#ifdef THL_HAVE_GL_RENDER
    if (!renderCtx_) {
        pendingUrl_ = url;
        pendingHeaders_ = headers;
        pendingStartMs_ = startPositionMs;
        return;
    }
#endif
    loadLocked(url, headers, startPositionMs);
}

void MpvPlayer::loadLocked(const std::string& url,
                           const std::map<std::string, std::string>& headers,
                           int64_t startPositionMs) {
    lastError_.clear();
    hasFrame_ = false;
    reachedEof_ = false;
#ifdef THL_HAVE_MPV
    auto* handle = static_cast<mpv_handle*>(mpv_);
    if (!headers.empty()) {
        std::string hdrFields;
        for (const auto& kv : headers) {
            if (!hdrFields.empty()) hdrFields += ",";
            hdrFields += kv.first + ": " + kv.second;
        }
        mpv_set_property_string(handle, "http-header-fields", hdrFields.c_str());
    } else {
        mpv_set_property_string(handle, "http-header-fields", "");
    }
    if (startPositionMs > 1000) {
        std::string startSec = std::to_string(static_cast<double>(startPositionMs) / 1000.0);
        mpv_set_property_string(handle, "start", startSec.c_str());
    } else {
        mpv_set_property_string(handle, "start", "0");
    }
    positionMs_ = startPositionMs;
    durationMs_ = 0;
    const char* cmd[] = {"loadfile", url.c_str(), "replace", nullptr};
    mpv_command_async(handle, 0, cmd);
    int flag = 0;
    mpv_set_property_async(handle, 0, "pause", MPV_FORMAT_FLAG, &flag);
    paused_ = false;
#else
    (void)url;
    (void)headers;
    (void)startPositionMs;
#endif
}

void MpvPlayer::togglePause() {
    setPaused(!paused_.load());
}

void MpvPlayer::setPaused(bool paused) {
    paused_ = paused;
    std::lock_guard<std::mutex> lock(mutex_);
#ifdef THL_HAVE_MPV
    if (!mpv_) return;
    int flag = paused ? 1 : 0;
    mpv_set_property_async(static_cast<mpv_handle*>(mpv_), 0, "pause", MPV_FORMAT_FLAG, &flag);
#endif
}

void MpvPlayer::stop() {
    std::lock_guard<std::mutex> lock(mutex_);
    pendingUrl_.clear();
    pendingHeaders_.clear();
    pendingStartMs_ = 0;
#ifdef THL_HAVE_MPV
    if (!mpv_) return;
    const char* cmd[] = {"stop", nullptr};
    mpv_command_async(static_cast<mpv_handle*>(mpv_), 0, cmd);
#endif
    paused_ = false;
    hasFrame_ = false;
    reachedEof_ = false;
    positionMs_ = 0;
    durationMs_ = 0;
}

void MpvPlayer::seekMs(int64_t posMs) {
    int64_t clamped = std::max<int64_t>(0, posMs);
    positionMs_ = clamped;
    std::lock_guard<std::mutex> lock(mutex_);
#ifdef THL_HAVE_MPV
    if (!mpv_) return;
    std::string sec = std::to_string(static_cast<double>(clamped) / 1000.0);
    const char* cmd[] = {"seek", sec.c_str(), "absolute", nullptr};
    mpv_command_async(static_cast<mpv_handle*>(mpv_), 0, cmd);
#endif
}

void MpvPlayer::seekRelativeSeconds(double seconds) {
    std::lock_guard<std::mutex> lock(mutex_);
#ifdef THL_HAVE_MPV
    if (!mpv_) return;
    std::string sec = std::to_string(seconds);
    const char* cmd[] = {"seek", sec.c_str(), "relative", nullptr};
    mpv_command_async(static_cast<mpv_handle*>(mpv_), 0, cmd);
#else
    (void)seconds;
#endif
}

void MpvPlayer::setSpeed(double speed) {
    double clamped = std::max(0.5, std::min(3.0, speed));
    std::lock_guard<std::mutex> lock(mutex_);
    speed_ = clamped;
#ifdef THL_HAVE_MPV
    if (!mpv_) return;
    mpv_set_property_async(static_cast<mpv_handle*>(mpv_), 0, "speed", MPV_FORMAT_DOUBLE, &clamped);
#endif
}

void MpvPlayer::setVolume(int volume) {
    int clamped = std::max(0, std::min(150, volume));
    std::lock_guard<std::mutex> lock(mutex_);
    volume_ = clamped;
#ifdef THL_HAVE_MPV
    if (!mpv_) return;
    double v = static_cast<double>(clamped);
    mpv_set_property_async(static_cast<mpv_handle*>(mpv_), 0, "volume", MPV_FORMAT_DOUBLE, &v);
#endif
}

void MpvPlayer::setFillMode(const std::string& mode) {
    fillMode_ = mode;
    std::lock_guard<std::mutex> lock(mutex_);
#ifdef THL_HAVE_MPV
    if (!mpv_) return;
    auto* handle = static_cast<mpv_handle*>(mpv_);
    if (mode == "cover") {
        mpv_set_property_string(handle, "panscan", "1.0");
        mpv_set_property_string(handle, "video-aspect-override", "-1");
    } else if (mode == "fill") {
        mpv_set_property_string(handle, "panscan", "0.0");
        mpv_set_property_string(handle, "video-aspect-override", "16:9");
    } else {
        mpv_set_property_string(handle, "panscan", "0.0");
        mpv_set_property_string(handle, "video-aspect-override", "-1");
    }
#endif
}

std::string MpvPlayer::lastError() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return lastError_;
}

void MpvPlayer::pollEvents() {
#ifdef THL_HAVE_MPV
    if (!mpv_) return;
    auto* handle = static_cast<mpv_handle*>(mpv_);
    bool eof = false;
    while (true) {
        mpv_event* ev = mpv_wait_event(handle, 0.0);
        if (!ev || ev->event_id == MPV_EVENT_NONE) break;
        if (ev->event_id == MPV_EVENT_END_FILE) {
            auto* endFile = static_cast<mpv_event_end_file*>(ev->data);
            if (endFile && endFile->reason == MPV_END_FILE_REASON_EOF) {
                reachedEof_ = true;
                eof = true;
            } else if (endFile && endFile->reason == MPV_END_FILE_REASON_ERROR) {
                std::lock_guard<std::mutex> lock(mutex_);
                lastError_ = std::string("播放失败: ") + mpv_error_string(endFile->error);
            }
        } else if (ev->event_id == MPV_EVENT_PROPERTY_CHANGE) {
            auto* prop = static_cast<mpv_event_property*>(ev->data);
            if (!prop || !prop->data) continue;
            if (ev->reply_userdata == 1 && prop->format == MPV_FORMAT_DOUBLE) {
                positionMs_ = static_cast<int64_t>(*static_cast<double*>(prop->data) * 1000.0);
            } else if (ev->reply_userdata == 2 && prop->format == MPV_FORMAT_DOUBLE) {
                durationMs_ = static_cast<int64_t>(*static_cast<double*>(prop->data) * 1000.0);
            } else if (ev->reply_userdata == 3 && prop->format == MPV_FORMAT_FLAG) {
                paused_ = (*static_cast<int*>(prop->data) != 0);
            } else if (ev->reply_userdata == 4 && prop->format == MPV_FORMAT_FLAG) {
                buffering_ = (*static_cast<int*>(prop->data) != 0);
            } else if (ev->reply_userdata == 5 && prop->format == MPV_FORMAT_INT64) {
                videoWidth_ = static_cast<int>(*static_cast<int64_t*>(prop->data));
            } else if (ev->reply_userdata == 6 && prop->format == MPV_FORMAT_INT64) {
                videoHeight_ = static_cast<int>(*static_cast<int64_t*>(prop->data));
            }
        }
    }
    std::function<void()> eofCb;
    if (eof) {
        std::lock_guard<std::mutex> lock(mutex_);
        eofCb = onEndOfFile_;
    }
    if (eofCb) {
        eofCb();
    }
#endif
}

}
