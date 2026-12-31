#include "ui/tabs/FeedTab.hpp"

#include <algorithm>
#include <thread>

#include "core/engine/CoreEngine.hpp"
#include "core/player/CencDecryptor.hpp"
#include "core/player/MpvPlayer.hpp"
#include "core/storage/LocalStore.hpp"
#include "ui/activities/DetailActivity.hpp"
#include "ui/activities/PlayerActivity.hpp"

namespace thl {

#ifdef THL_HAVE_BOREALIS
namespace {

std::string formatFeedMs(int64_t ms) {
    int sec = static_cast<int>(ms / 1000);
    if (sec < 0) sec = 0;
    return std::to_string(sec / 60) + ":" + (sec % 60 < 10 ? "0" : "") + std::to_string(sec % 60);
}

}

FeedTab::FeedTab() : brls::Box(brls::Axis::COLUMN) {
    setGrow(1.0f);
    setBackgroundColor(nvgRGB(0, 0, 0));
    danmaku_.setEnabled(LocalStore::instance().preferences().danmakuEnabled);

    auto* stage = new brls::Box(brls::Axis::COLUMN);
    stage->setGrow(1.0f);
    stage->setClipsToBounds(true);

    videoSurface_ = new VideoSurface();
    videoSurface_->setPositionType(brls::PositionType::ABSOLUTE);
    videoSurface_->setPositionTop(0);
    videoSurface_->setPositionBottom(0);
    videoSurface_->setPositionLeft(0);
    videoSurface_->setPositionRight(0);
    stage->addView(videoSurface_);

    danmakuOverlay_ = new DanmakuOverlay();
    danmakuOverlay_->setPositionType(brls::PositionType::ABSOLUTE);
    danmakuOverlay_->setPositionTop(0);
    danmakuOverlay_->setPositionBottom(0);
    danmakuOverlay_->setPositionLeft(0);
    danmakuOverlay_->setPositionRight(0);
    stage->addView(danmakuOverlay_);

    auto* overlay = new brls::Box(brls::Axis::COLUMN);
    overlay->setPositionType(brls::PositionType::ABSOLUTE);
    overlay->setPositionTop(0);
    overlay->setPositionBottom(0);
    overlay->setPositionLeft(0);
    overlay->setPositionRight(0);

    auto* badge = new brls::Box(brls::Axis::ROW);
    badge->setPositionType(brls::PositionType::ABSOLUTE);
    badge->setPositionTop(20);
    badge->setPositionLeft(22);
    badge->setBackgroundColor(nvgRGBA(255, 31, 56, 220));
    badge->setCornerRadius(10);
    badge->setPadding(4, 12, 4, 12);
    auto* badgeLbl = new brls::Label();
    badgeLbl->setText("推荐视频流");
    badgeLbl->setFontSize(12);
    badgeLbl->setTextColor(nvgRGB(255, 255, 255));
    badge->addView(badgeLbl);
    overlay->addView(badge);

    auto* titleShade = new brls::Box(brls::Axis::COLUMN);
    titleShade->setPositionType(brls::PositionType::ABSOLUTE);
    titleShade->setPositionBottom(22);
    titleShade->setPositionLeft(22);
    titleShade->setPositionRight(166);
    titleShade->setPadding(12, 16, 12, 14);
    titleShade->setCornerRadius(12);
    titleShade->setBackgroundColor(nvgRGBA(10, 10, 16, 165));

    statusLabel_ = new brls::Label();
    statusLabel_->setFontSize(13);
    statusLabel_->setTextColor(nvgRGBA(255, 255, 255, 215));
    statusLabel_->setText("正在获取推荐视频...");
    titleShade->addView(statusLabel_);

    titleLabel_ = new brls::Label();
    titleLabel_->setFontSize(22);
    titleLabel_->setMarginTop(6);
    titleLabel_->setTextColor(nvgRGB(255, 255, 255));
    titleLabel_->setText("推荐剧场");
    titleShade->addView(titleLabel_);

    metaLabel_ = new brls::Label();
    metaLabel_->setFontSize(13);
    metaLabel_->setMarginTop(5);
    metaLabel_->setTextColor(nvgRGBA(230, 232, 240, 225));
    titleShade->addView(metaLabel_);

    introLabel_ = new brls::Label();
    introLabel_->setFontSize(13);
    introLabel_->setMarginTop(5);
    introLabel_->setSingleLine(true);
    introLabel_->setTextColor(nvgRGBA(205, 208, 222, 220));
    titleShade->addView(introLabel_);

    timeLabel_ = new brls::Label();
    timeLabel_->setFontSize(12);
    timeLabel_->setMarginTop(6);
    timeLabel_->setTextColor(nvgRGBA(255, 255, 255, 205));
    timeLabel_->setText("0:00 / 0:00");
    titleShade->addView(timeLabel_);

    overlay->addView(titleShade);

    auto* actionCol = new brls::Box(brls::Axis::COLUMN);
    actionCol->setPositionType(brls::PositionType::ABSOLUTE);
    actionCol->setPositionBottom(22);
    actionCol->setPositionRight(22);
    actionCol->setWidth(124);
    actionCol->setAlignItems(brls::AlignItems::STRETCH);
    actionCol->setJustifyContent(brls::JustifyContent::FLEX_END);

    auto makeBtn = [&](const std::string& text, bool primary, std::function<void()> onClick) {
        auto* btn = new brls::Button();
        btn->setStyle(primary ? &brls::BUTTONSTYLE_PRIMARY : &brls::BUTTONSTYLE_DEFAULT);
        btn->setText(text);
        btn->setFontSize(14);
        btn->setTextColor(nvgRGB(255, 255, 255));
        btn->setBackgroundColor(primary ? nvgRGB(255, 31, 56) : nvgRGBA(20, 20, 28, 195));
        btn->setCornerRadius(12);
        btn->setPadding(8, 12, 8, 12);
        btn->setMarginTop(10);
        btn->registerClickAction([onClick](brls::View*) {
            onClick();
            return true;
        });
        actionCol->addView(btn);
        return btn;
    };

    playBtn_ = makeBtn("暂停", false, [this]() {
        MpvPlayer::instance().togglePause();
        playBtn_->setText(MpvPlayer::instance().isPaused() ? "播放" : "暂停");
    });
    makeBtn("看正片", true, [this]() {
        if (!currentDetail_.id.empty()) {
            brls::Application::pushActivity(new PlayerActivity(currentDetail_, 1));
        } else if (currentIndex_ < items_.size()) {
            brls::Application::pushActivity(new DetailActivity(items_[currentIndex_].id, items_[currentIndex_].title));
        }
    });
    favBtn_ = makeBtn("收藏", false, [this]() {
        if (currentIndex_ >= items_.size()) return;
        const auto& item = items_[currentIndex_];
        bool next = !LocalStore::instance().isFollowed(item.id);
        LocalStore::instance().setFollowed(item.id, next, &item);
        favBtn_->setText(next ? "已收藏" : "收藏");
        brls::Application::notify(next ? "已加入追剧收藏" : "已取消收藏");
    });
    danmakuBtn_ = makeBtn(danmaku_.isEnabled() ? "弹幕开" : "弹幕关", false, [this]() {
        danmaku_.setEnabled(!danmaku_.isEnabled());
        danmakuBtn_->setText(danmaku_.isEnabled() ? "弹幕开" : "弹幕关");
    });
    makeBtn("上一条", false, [this]() { prevItem(); });
    makeBtn("下一条", false, [this]() { nextItem(); });
    makeBtn("换一批", false, [this]() { loadFeed(true); });

    overlay->addView(actionCol);
    stage->addView(overlay);
    addView(stage);

    timer_.setCallback([this]() { onTick(); });
    timer_.start(120);

    auto alive = alive_;
    MpvPlayer::instance().setOnEndOfFile([this, alive]() {
        brls::sync([this, alive]() {
            if (alive->load()) nextItem();
        });
    });

    loadFeed(true);
}

FeedTab::~FeedTab() {
    alive_->store(false);
    requestGen_->fetch_add(1);
    timer_.stop();
    MpvPlayer::instance().setOnEndOfFile(nullptr);
    MpvPlayer::instance().stop();
}

void FeedTab::onTick() {
    int64_t pos = MpvPlayer::instance().positionMs();
    int64_t dur = MpvPlayer::instance().durationMs();
    timeLabel_->setText(formatFeedMs(pos) + " / " + formatFeedMs(dur));
    danmaku_.loadWindowAsync(pos);
    danmakuOverlay_->updateItems(danmaku_.activeAt(pos));
    if (MpvPlayer::instance().hasVideoFrame() && MpvPlayer::instance().videoWidth() > 0) {
        statusLabel_->setText("");
        statusLabel_->setVisibility(brls::Visibility::GONE);
    }
    std::string err = MpvPlayer::instance().lastError();
    if (!err.empty()) {
        statusLabel_->setText(err);
        statusLabel_->setVisibility(brls::Visibility::VISIBLE);
    }
    if (playBtn_) playBtn_->setText(MpvPlayer::instance().isPaused() ? "播放" : "暂停");
}

void FeedTab::loadFeed(bool reset) {
    if (reset) {
        page_ = 1;
        session_.clear();
        currentIndex_ = 0;
    } else {
        ++page_;
    }
    int pg = page_;
    std::string sess = session_;
    auto alive = alive_;
    auto reqGen = requestGen_;
    int myGen = reqGen->fetch_add(1) + 1;
    statusLabel_->setText("正在获取推荐视频...");
    statusLabel_->setVisibility(brls::Visibility::VISIBLE);
    std::thread([this, alive, reqGen, myGen, pg, reset, sess]() {
        auto list = CoreEngine::instance().getFeedDramas(pg, sess);
        brls::sync([this, alive, reqGen, myGen, list, reset]() {
            if (!alive->load() || reqGen->load() != myGen) return;
            if (reset) items_ = list;
            else items_.insert(items_.end(), list.begin(), list.end());
            if (items_.empty()) {
                statusLabel_->setText("暂无推荐视频，点击“换一批”重试");
                statusLabel_->setVisibility(brls::Visibility::VISIBLE);
                return;
            }
            playCurrentItem();
        });
    }).detach();
}

void FeedTab::prevItem() {
    if (items_.empty()) return;
    currentIndex_ = (currentIndex_ + items_.size() - 1) % items_.size();
    playCurrentItem();
}

void FeedTab::nextItem() {
    if (items_.empty()) return;
    if (currentIndex_ + 1 >= items_.size()) {
        loadFeed(false);
        return;
    }
    ++currentIndex_;
    playCurrentItem();
}

void FeedTab::playCurrentItem() {
    if (currentIndex_ >= items_.size()) return;
    DramaItem item = items_[currentIndex_];
    titleLabel_->setText(item.title);
    metaLabel_->setText(item.remarks.empty() ? ("共 " + std::to_string(item.episodeCount) + " 集") : item.remarks);
    introLabel_->setText(item.intro.empty() ? "正在自动播放第 1 集，点击「看正片」打开完整选集" : item.intro);
    favBtn_->setText(LocalStore::instance().isFollowed(item.id) ? "已收藏" : "收藏");
    statusLabel_->setText("正在解析《" + item.title + "》第 1 集...");
    statusLabel_->setVisibility(brls::Visibility::VISIBLE);

    size_t targetIdx = currentIndex_;
    auto alive = alive_;
    auto reqGen = requestGen_;
    int myGen = reqGen->fetch_add(1) + 1;
    std::thread([this, alive, reqGen, myGen, item, targetIdx]() {
        bool ok = false;
        DramaDetail detail = CoreEngine::instance().getDramaDetail(item.id, &ok);
        if (!alive->load() || reqGen->load() != myGen) return;
        if (!ok || detail.episodes.empty()) {
            brls::sync([this, alive, reqGen, myGen, targetIdx]() {
                if (alive->load() && reqGen->load() == myGen && targetIdx == currentIndex_) {
                    statusLabel_->setText("暂无可播放分集，请切下一条");
                }
            });
            return;
        }
        const auto& ep = detail.episodes.front();
        PlayResult play = CoreEngine::instance().resolvePlayback(ep.flag, ep.rawUrl, 720, detail.id);
        if (!alive->load() || reqGen->load() != myGen) return;
        if (play.url.empty()) {
            brls::sync([this, alive, reqGen, myGen, targetIdx, play]() {
                if (alive->load() && reqGen->load() == myGen && targetIdx == currentIndex_) {
                    statusLabel_->setText("解析失败: " + (play.error.empty() ? "无播放地址" : play.error));
                }
            });
            return;
        }
        std::string playTarget = play.url;
        if (play.isEncrypted()) {
            brls::sync([this, alive, reqGen, myGen, targetIdx]() {
                if (alive->load() && reqGen->load() == myGen && targetIdx == currentIndex_) {
                    statusLabel_->setText("正在执行 CENC 流式解密...");
                }
            });
            std::string err;
            playTarget = CencDecryptor::fetchAndDecryptToCache(
                play.url, play.headers, play.decryptionKey, detail.id + "_feed_ep1", nullptr, &err);
            if (!alive->load() || reqGen->load() != myGen) return;
            if (playTarget.empty()) {
                brls::sync([this, alive, reqGen, myGen, targetIdx, err]() {
                    if (alive->load() && reqGen->load() == myGen && targetIdx == currentIndex_) {
                        statusLabel_->setText("解密失败: " + err);
                    }
                });
                return;
            }
        }
        brls::sync([this, alive, reqGen, myGen, targetIdx, detail, play, playTarget]() {
            if (!alive->load() || reqGen->load() != myGen || targetIdx != currentIndex_) return;
            currentDetail_ = detail;
            danmaku_.reset(play.danmakuId);
            danmaku_.loadWindowAsync(0);
            MpvPlayer::instance().load(playTarget, play.isEncrypted() ? std::map<std::string, std::string>{} : play.headers, 0);
            statusLabel_->setText(play.isEncrypted() ? "CENC 已解密，缓冲首帧中..." : "缓冲首帧中...");
        });
    }).detach();
}
#endif

}
