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

    int64_t positionMs() const { return positionMs_; }
    int64_t durationMs() const { return durationMs_; }
    bool isBuffering() const { return buffering_; }

    void pollEvents();
    void setOnEndOfFile(std::function<void()> cb) { onEndOfFile_ = std::move(cb); }

private:
    MpvPlayer() = default;
    ~MpvPlayer();

    void* mpv_ = nullptr;
    std::atomic<bool> initialized_{false};
    std::atomic<bool> paused_{false};
    std::atomic<bool> buffering_{false};
    std::atomic<int64_t> positionMs_{0};
    std::atomic<int64_t> durationMs_{0};
    double speed_ = 1.0;
    int volume_ = 100;
    std::mutex mutex_;
    std::function<void()> onEndOfFile_;
};

}
