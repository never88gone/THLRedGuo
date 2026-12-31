#pragma once

#include <atomic>
#include <cstdint>
#include <functional>
#include <map>
#include <mutex>
#include <string>

namespace thl {

class MpvPlayer {
public:
    static MpvPlayer& instance();

    bool initialize();
    void destroy();
    bool isInitialized() const { return initialized_; }

    bool initRenderContext(void* (*getProcAddress)(void*, const char*), void* procCtx = nullptr);
    void destroyRenderContext();
    bool hasRenderContext() const { return renderCtx_ != nullptr; }
    unsigned int renderToTexture(int width, int height);
    bool consumeRenderUpdate();
    bool hasVideoFrame() const { return hasFrame_; }

    void load(const std::string& url,
              const std::map<std::string, std::string>& headers,
              int64_t startPositionMs = 0);
    void togglePause();
    void setPaused(bool paused);
    bool isPaused() const { return paused_; }
    void stop();

    void seekMs(int64_t positionMs);
    void seekRelativeSeconds(double seconds);
    void setSpeed(double speed);
    double speed() const { return speed_; }
    void setVolume(int volume);
    int volume() const { return volume_; }
    void setFillMode(const std::string& mode);
    std::string fillMode() const { return fillMode_; }

    int64_t positionMs() const { return positionMs_; }
    int64_t durationMs() const { return durationMs_; }
    int videoWidth() const { return videoWidth_; }
    int videoHeight() const { return videoHeight_; }
    bool isBuffering() const { return buffering_; }
    bool reachedEof() const { return reachedEof_; }
    std::string lastError() const;

    void pollEvents();
    void setOnEndOfFile(std::function<void()> cb) {
        std::lock_guard<std::mutex> lock(mutex_);
        onEndOfFile_ = std::move(cb);
    }

private:
    MpvPlayer() = default;
    ~MpvPlayer();

    void ensureFboLocked(int width, int height);
    void destroyFboLocked();
    void loadLocked(const std::string& url,
                    const std::map<std::string, std::string>& headers,
                    int64_t startPositionMs);

    void* mpv_ = nullptr;
    void* renderCtx_ = nullptr;
    std::string pendingUrl_;
    std::map<std::string, std::string> pendingHeaders_;
    int64_t pendingStartMs_ = 0;
    unsigned int fbo_ = 0;
    unsigned int tex_ = 0;
    int fboWidth_ = 0;
    int fboHeight_ = 0;

    std::atomic<bool> initialized_{false};
    std::atomic<bool> paused_{false};
    std::atomic<bool> buffering_{false};
    std::atomic<bool> renderNeedsUpdate_{false};
    std::atomic<bool> hasFrame_{false};
    std::atomic<bool> reachedEof_{false};
    std::atomic<int64_t> positionMs_{0};
    std::atomic<int64_t> durationMs_{0};
    std::atomic<int> videoWidth_{0};
    std::atomic<int> videoHeight_{0};
    double speed_ = 1.0;
    int volume_ = 100;
    std::string fillMode_ = "contain";
    std::string lastError_;
    mutable std::mutex mutex_;
    std::function<void()> onEndOfFile_;
};

}
