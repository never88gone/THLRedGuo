#include "core/player/PlaybackPreloader.hpp"

#include <thread>

#include "core/engine/CoreEngine.hpp"
#include "core/player/CencDecryptor.hpp"

namespace thl {

PlaybackPreloader& PlaybackPreloader::instance() {
    static PlaybackPreloader inst;
    return inst;
}

void PlaybackPreloader::preloadAsync(const std::string& dramaId, const EpisodeInfo& ep, int quality) {
    if (dramaId.empty() || ep.rawUrl.empty()) return;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        if (preloaded_ && preloaded_->dramaId == dramaId && preloaded_->episodeIndex == ep.index) {
            return;
        }
    }
    std::thread([this, dramaId, ep, quality]() {
        PlayResult res = CoreEngine::instance().resolvePlayback(ep.flag, ep.rawUrl, quality, dramaId);
        if (res.url.empty()) return;
        std::string localPath;
        if (res.isEncrypted()) {
            localPath = CencDecryptor::fetchAndDecryptToCache(res.url, res.headers, res.decryptionKey,
                                                              dramaId + "_" + std::to_string(ep.index) + "_" + std::to_string(quality));
        }
        std::lock_guard<std::mutex> lock(mutex_);
        preloaded_ = PreloadedEpisode{dramaId, ep.index, res, localPath};
    }).detach();
}

std::optional<PreloadedEpisode> PlaybackPreloader::take(const std::string& dramaId, int episodeIndex) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (preloaded_ && preloaded_->dramaId == dramaId && preloaded_->episodeIndex == episodeIndex) {
        auto out = preloaded_;
        preloaded_.reset();
        return out;
    }
    return std::nullopt;
}

void PlaybackPreloader::clear() {
    std::lock_guard<std::mutex> lock(mutex_);
    preloaded_.reset();
}

}
