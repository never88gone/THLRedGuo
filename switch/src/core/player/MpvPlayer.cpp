#include "core/player/MpvPlayer.hpp"

#include <algorithm>

#ifdef THL_HAVE_MPV
#include <mpv/client.h>
#endif

#include "core/log/RuntimeLogger.hpp"

namespace thl {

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
    if (!handle) return false;
    mpv_set_option_string(handle, "vo", "libmpv");
    mpv_set_option_string(handle, "hwdec", "auto-safe");
    mpv_set_option_string(handle, "cache", "yes");
    mpv_set_option_string(handle, "demuxer-max-bytes", "32MiB");
    mpv_set_option_string(handle, "demuxer-max-back-bytes", "8MiB");
    mpv_set_option_string(handle, "keep-open", "no");
    mpv_set_option_string(handle, "ytdl", "no");
    mpv_set_option_string(handle, "audio-client-name", "THLRedLook");
    if (mpv_initialize(handle) < 0) {
        mpv_terminate_destroy(handle);
        return false;
    }
    mpv_observe_property(handle, 1, "time-pos", MPV_FORMAT_DOUBLE);
    mpv_observe_property(handle, 2, "duration", MPV_FORMAT_DOUBLE);
    mpv_observe_property(handle, 3, "pause", MPV_FORMAT_FLAG);
    mpv_observe_property(handle, 4, "paused-for-cache", MPV_FORMAT_FLAG);
    mpv_ = handle;
    initialized_ = true;
    RuntimeLogger::instance().info("MpvPlayer", "libmpv 硬件解码引擎初始化完成");
    return true;
#else
    RuntimeLogger::instance().warn("MpvPlayer", "当前构建未链接 libmpv");
    return false;
#endif
}

void MpvPlayer::destroy() {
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
#ifdef THL_HAVE_MPV
    auto* handle = static_cast<mpv_handle*>(mpv_);
    if (!headers.empty()) {
        std::string hdrFields;
        for (const auto& kv : headers) {
            if (!hdrFields.empty()) hdrFields += ",";
            hdrFields += kv.first + ": " + kv.second;
        }
        mpv_set_option_string(handle, "http-header-fields", hdrFields.c_str());
    }
    if (startPositionMs > 1000) {
        std::string startSec = std::to_string(static_cast<double>(startPositionMs) / 1000.0);
        mpv_set_option_string(handle, "start", startSec.c_str());
    } else {
        mpv_set_option_string(handle, "start", "0");
    }
    positionMs_ = startPositionMs;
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
#ifdef THL_HAVE_MPV
    if (!mpv_) return;
    const char* cmd[] = {"stop", nullptr};
    mpv_command_async(static_cast<mpv_handle*>(mpv_), 0, cmd);
#endif
    paused_ = false;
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
    speed_ = std::max(0.5, std::min(3.0, speed));
    std::lock_guard<std::mutex> lock(mutex_);
#ifdef THL_HAVE_MPV
    if (!mpv_) return;
    mpv_set_property_async(static_cast<mpv_handle*>(mpv_), 0, "speed", MPV_FORMAT_DOUBLE, &speed_);
#endif
}

void MpvPlayer::setVolume(int volume) {
    volume_ = std::max(0, std::min(150, volume));
    std::lock_guard<std::mutex> lock(mutex_);
#ifdef THL_HAVE_MPV
    if (!mpv_) return;
    double v = static_cast<double>(volume_);
    mpv_set_property_async(static_cast<mpv_handle*>(mpv_), 0, "volume", MPV_FORMAT_DOUBLE, &v);
#endif
}

void MpvPlayer::setFillMode(const std::string& mode) {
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
#else
    (void)mode;
#endif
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
                eof = true;
            }
        } else if (ev->event_id == MPV_EVENT_PROPERTY_CHANGE) {
            auto* prop = static_cast<mpv_event_property*>(ev->data);
            if (!prop || !prop->data) continue;
            if (prop->reply_userdata == 1 && prop->format == MPV_FORMAT_DOUBLE) {
                positionMs_ = static_cast<int64_t>(*static_cast<double*>(prop->data) * 1000.0);
            } else if (prop->reply_userdata == 2 && prop->format == MPV_FORMAT_DOUBLE) {
                durationMs_ = static_cast<int64_t>(*static_cast<double*>(prop->data) * 1000.0);
            } else if (prop->reply_userdata == 3 && prop->format == MPV_FORMAT_FLAG) {
                paused_ = (*static_cast<int*>(prop->data) != 0);
            } else if (prop->reply_userdata == 4 && prop->format == MPV_FORMAT_FLAG) {
                buffering_ = (*static_cast<int*>(prop->data) != 0);
            }
        }
    }
    if (eof && onEndOfFile_) {
        onEndOfFile_();
    }
#endif
}

}
