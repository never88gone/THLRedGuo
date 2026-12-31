#include "ui/activities/PlayerActivity.hpp"

#include <array>
#include <thread>

#include "core/download/DownloadManager.hpp"
#include "core/engine/CoreEngine.hpp"
#include "core/player/CencDecryptor.hpp"
#include "core/player/MpvPlayer.hpp"
#include "core/player/PlaybackPreloader.hpp"
#include "core/storage/LocalStore.hpp"

namespace thl {

#ifdef THL_HAVE_BOREALIS
namespace {

std::string formatMs(int64_t ms) {
    int sec = static_cast<int>(ms / 1000);
    if (sec < 0) sec = 0;
    int m = sec / 60;
    int s = sec % 60;
    return std::to_string(m) + ":" + (s < 10 ? "0" : "") + std::to_string(s);
}

const std::array<double, 5> kSpeeds = {0.75, 1.0, 1.25, 1.5, 2.0};
const std::array<const char*, 3> kFillModes = {"contain", "cover", "fill"};

}

PlayerActivity::PlayerActivity(DramaDetail detail, int startEpisode)
    : detail_(std::move(detail)), currentEpisode_(std::max(1, startEpisode)) {
    auto prefs = LocalStore::instance().preferences();
    currentQuality_ = prefs.preferredQuality;
    danmaku_.setEnabled(prefs.danmakuEnabled);
}

PlayerActivity::~PlayerActivity() {
    saveProgress();
    MpvPlayer::instance().stop();
}

brls::View* PlayerActivity::createContentView() {
    auto* root = new brls::Box(brls::Axis::COLUMN);
    root->setBackgroundColor(nvgRGBA(0, 0, 0, 255));
    root->setGrow(1.0f);

    danmakuOverlay_ = new DanmakuOverlay();
    danmakuOverlay_->setGrow(1.0f);
    root->addView(danmakuOverlay_);

    hudBox_ = new brls::Box(brls::Axis::COLUMN);
    hudBox_->setPadding(20);
    hudBox_->setBackgroundColor(nvgRGBA(0, 0, 0, 165));
    hudBox_->setPositionType(brls::PositionType::ABSOLUTE);
    hudBox_->setPositionLeft(0);
    hudBox_->setPositionRight(0);
    hudBox_->setPositionBottom(0);

    titleLabel_ = new brls::Label();
    titleLabel_->setFontSize(20);
    titleLabel_->setTextColor(nvgRGBA(255, 255, 255, 255));
    hudBox_->addView(titleLabel_);

    statusLabel_ = new brls::Label();
    statusLabel_->setFontSize(14);
    statusLabel_->setMarginTop(6);
    statusLabel_->setTextColor(nvgRGBA(210, 210, 220, 255));
    hudBox_->addView(statusLabel_);

    timeLabel_ = new brls::Label();
    timeLabel_->setFontSize(14);
    timeLabel_->setMarginTop(6);
    timeLabel_->setTextColor(nvgRGBA(255, 255, 255, 230));
    hudBox_->addView(timeLabel_);

    root->addView(hudBox_);

    root->registerAction("播放/暂停", brls::ControllerButton::BUTTON_A, [](brls::View*) {
        MpvPlayer::instance().togglePause();
        return true;
    });
    root->registerAction("返回", brls::ControllerButton::BUTTON_B, [this](brls::View*) {
        if (hudVisible_) {
            hudVisible_ = false;
            hudBox_->setVisibility(brls::Visibility::GONE);
        } else {
            brls::Application::popActivity();
        }
        return true;
    });
    root->registerAction("弹幕", brls::ControllerButton::BUTTON_X, [this](brls::View*) {
        danmaku_.setEnabled(!danmaku_.isEnabled());
        auto p = LocalStore::instance().preferences();
        p.danmakuEnabled = danmaku_.isEnabled();
        LocalStore::instance().setPreferences(p);
        updateHudText();
        return true;
    });
    root->registerAction("显隐控条", brls::ControllerButton::BUTTON_Y, [this](brls::View*) {
        hudVisible_ = !hudVisible_;
        hudBox_->setVisibility(hudVisible_ ? brls::Visibility::VISIBLE : brls::Visibility::GONE);
        return true;
    });
    root->registerAction("上一集", brls::ControllerButton::BUTTON_LB, [this](brls::View*) {
        if (currentEpisode_ > 1) playEpisode(currentEpisode_ - 1);
        return true;
    });
    root->registerAction("下一集", brls::ControllerButton::BUTTON_RB, [this](brls::View*) {
        if (currentEpisode_ < static_cast<int>(detail_.episodes.size())) playEpisode(currentEpisode_ + 1);
        return true;
    });
    root->registerAction("快退10秒", brls::ControllerButton::BUTTON_LEFT, [](brls::View*) {
        MpvPlayer::instance().seekRelativeSeconds(-10.0);
        return true;
    });
    root->registerAction("快进10秒", brls::ControllerButton::BUTTON_RIGHT, [](brls::View*) {
        MpvPlayer::instance().seekRelativeSeconds(10.0);
        return true;
    });
    root->registerAction("倍速", brls::ControllerButton::BUTTON_RT, [this](brls::View*) {
        cycleSpeed();
        return true;
    });
    root->registerAction("画质", brls::ControllerButton::BUTTON_START, [this](brls::View*) {
        cycleQuality();
        return true;
    });
    root->registerAction("比例", brls::ControllerButton::BUTTON_BACK, [this](brls::View*) {
        cycleFillMode();
        return true;
    });

    MpvPlayer::instance().setOnEndOfFile([this]() {
        if (LocalStore::instance().preferences().autoAdvance &&
            currentEpisode_ < static_cast<int>(detail_.episodes.size())) {
            brls::sync([this]() { playEpisode(currentEpisode_ + 1); });
        }
    });

    playEpisode(currentEpisode_);
    return root;
}

void PlayerActivity::playEpisode(int episodeIndex) {
    saveProgress();
    currentEpisode_ = episodeIndex;
    updateHudText();
    statusLabel_->setText("正在解析第 " + std::to_string(episodeIndex) + " 集...");

    const EpisodeInfo* target = nullptr;
    for (const auto& ep : detail_.episodes) {
        if (ep.index == episodeIndex) { target = &ep; break; }
    }
    if (!target) {
        statusLabel_->setText("未找到该集信息");
        return;
    }

    int64_t resumePos = 0;
    auto hist = LocalStore::instance().findHistory(detail_.id);
    if (hist.episode == episodeIndex && hist.positionMs > 2000) {
        resumePos = hist.positionMs;
    }

    std::string offline = DownloadManager::instance().findLocalFile(detail_.id, episodeIndex);
    if (!offline.empty()) {
        MpvPlayer::instance().load(offline, {}, resumePos);
        statusLabel_->setText("正在播放本地离线视频");
        return;
    }

    EpisodeInfo epCopy = *target;
    int quality = currentQuality_;
    std::string dramaId = detail_.id;
    std::thread([this, epCopy, quality, dramaId, resumePos]() {
        std::string playTarget;
        PlayResult play;
        auto pre = PlaybackPreloader::instance().take(dramaId, epCopy.index);
        if (pre.has_value()) {
            play = pre->playResult;
            playTarget = pre->localFilePath;
        } else {
            play = CoreEngine::instance().resolvePlayback(epCopy.flag, epCopy.rawUrl, quality, dramaId);
        }
        if (play.url.empty()) {
            brls::sync([this, play]() {
                statusLabel_->setText("解析失败: " + (play.error.empty() ? "未知错误" : play.error));
            });
            return;
        }
        if (playTarget.empty() && play.isEncrypted()) {
            brls::sync([this]() { statusLabel_->setText("正在执行 CENC 流式解密..."); });
            std::string err;
            playTarget = CencDecryptor::fetchAndDecryptToCache(
                play.url, play.headers, play.decryptionKey,
                dramaId + "_" + std::to_string(epCopy.index) + "_" + std::to_string(quality),
                nullptr, &err);
            if (playTarget.empty()) {
                brls::sync([this, err]() { statusLabel_->setText("解密失败: " + err); });
                return;
            }
        }
        if (playTarget.empty()) playTarget = play.url;

        brls::sync([this, play, playTarget, resumePos]() {
            currentPlay_ = play;
            danmaku_.reset(play.danmakuId);
            danmaku_.loadWindowAsync(resumePos);
            MpvPlayer::instance().load(playTarget, play.isEncrypted() ? std::map<std::string, std::string>{} : play.headers, resumePos);
            statusLabel_->setText(play.isEncrypted() ? "CENC 已解密 · 硬解播放中" : "在线硬解播放中");
            updateHudText();
        });

        for (const auto& ep : detail_.episodes) {
            if (ep.index == epCopy.index + 1) {
                PlaybackPreloader::instance().preloadAsync(dramaId, ep, quality);
                break;
            }
        }
    }).detach();
}

void PlayerActivity::saveProgress() {
    int64_t pos = MpvPlayer::instance().positionMs();
    int64_t dur = MpvPlayer::instance().durationMs();
    if (detail_.id.empty()) return;
    LocalStore::instance().recordHistory({
        detail_.id, detail_.title, detail_.coverUrl,
        currentEpisode_, currentPlay_.episodeId, pos, dur, 0
    });
}

void PlayerActivity::cycleSpeed() {
    double cur = MpvPlayer::instance().speed();
    size_t nextIdx = 0;
    for (size_t i = 0; i < kSpeeds.size(); ++i) {
        if (kSpeeds[i] > cur + 0.05) { nextIdx = i; break; }
    }
    MpvPlayer::instance().setSpeed(kSpeeds[nextIdx]);
    updateHudText();
}

void PlayerActivity::cycleQuality() {
    if (currentPlay_.qualities.empty()) {
        currentQuality_ = (currentQuality_ == 1080) ? 720 : 1080;
    } else {
        size_t idx = 0;
        for (size_t i = 0; i < currentPlay_.qualities.size(); ++i) {
            if (currentPlay_.qualities[i] == currentQuality_) {
                idx = (i + 1) % currentPlay_.qualities.size();
                break;
            }
        }
        currentQuality_ = currentPlay_.qualities[idx];
    }
    playEpisode(currentEpisode_);
}

void PlayerActivity::cycleFillMode() {
    fillModeIndex_ = (fillModeIndex_ + 1) % kFillModes.size();
    MpvPlayer::instance().setFillMode(kFillModes[fillModeIndex_]);
    updateHudText();
}

void PlayerActivity::updateHudText() {
    titleLabel_->setText(detail_.title + " · 第 " + std::to_string(currentEpisode_) + " 集");
    timeLabel_->setText(formatMs(MpvPlayer::instance().positionMs()) + " / " +
                        formatMs(MpvPlayer::instance().durationMs()) +
                        "   |   " + std::to_string(currentQuality_) + "P" +
                        "   |   " + std::to_string(MpvPlayer::instance().speed()).substr(0, 4) + "x" +
                        "   |   弹幕:" + (danmaku_.isEnabled() ? "开" : "关"));
}
#endif

}
