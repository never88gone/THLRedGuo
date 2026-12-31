#include "ui/activities/PlayerActivity.hpp"

#include <algorithm>
#include <array>
#include <thread>

#include "core/download/DownloadManager.hpp"
#include "core/engine/CoreEngine.hpp"
#include "core/player/CencDecryptor.hpp"
#include "core/player/MpvPlayer.hpp"
#include "core/player/PlaybackPreloader.hpp"
#include "core/storage/LocalStore.hpp"
#include "ui/activities/DetailActivity.hpp"

namespace thl {

#ifdef THL_HAVE_BOREALIS
namespace {

constexpr int kEpsPerPage = 50;
const std::array<double, 5> kSpeeds = {0.75, 1.0, 1.25, 1.5, 2.0};
const std::array<const char*, 3> kFillModes = {"contain", "cover", "fill"};

std::string formatMs(int64_t ms) {
    int sec = static_cast<int>(ms / 1000);
    if (sec < 0) sec = 0;
    int m = sec / 60;
    int s = sec % 60;
    return std::to_string(m) + ":" + (s < 10 ? "0" : "") + std::to_string(s);
}

std::string formatSpeed(double s) {
    if (s < 0.8) return "0.75x";
    if (s < 1.1) return "1.0x";
    if (s < 1.35) return "1.25x";
    if (s < 1.75) return "1.5x";
    return "2.0x";
}

}

PlayerActivity::PlayerActivity(DramaDetail detail, int startEpisode, std::string directLocalFile)
    : detail_(std::move(detail)),
      currentEpisode_(std::max(1, startEpisode)),
      directLocalFile_(std::move(directLocalFile)) {
    auto prefs = LocalStore::instance().preferences();
    currentQuality_ = prefs.preferredQuality;
    danmaku_.setEnabled(prefs.danmakuEnabled);
    epPage_ = (currentEpisode_ - 1) / kEpsPerPage;
}

PlayerActivity::~PlayerActivity() {
    alive_->store(false);
    requestGen_->fetch_add(1);
    tickTimer_.stop();
    MpvPlayer::instance().setOnEndOfFile(nullptr);
    saveProgress();
    MpvPlayer::instance().stop();
}

brls::View* PlayerActivity::createContentView() {
    auto* root = new brls::Box(brls::Axis::COLUMN);
    root->setGrow(1.0f);
    root->setBackgroundColor(nvgRGB(11, 11, 15));

    topBar_ = new brls::Box(brls::Axis::ROW);
    topBar_->setHeight(48);
    topBar_->setPadding(0, 16, 0, 12);
    topBar_->setBackgroundColor(nvgRGB(14, 15, 20));
    topBar_->setAlignItems(brls::AlignItems::CENTER);

    auto* backBtn = new brls::Button();
    backBtn->setStyle(&brls::BUTTONSTYLE_BORDERLESS);
    backBtn->setText("←");
    backBtn->setFontSize(18);
    backBtn->setTextColor(nvgRGB(244, 244, 247));
    backBtn->setPadding(4, 10, 4, 10);
    backBtn->registerClickAction([](brls::View*) {
        brls::Application::popActivity();
        return true;
    });
    topBar_->addView(backBtn);

    titleLabel_ = new brls::Label();
    titleLabel_->setFontSize(18);
    titleLabel_->setTextColor(nvgRGB(244, 244, 247));
    titleLabel_->setMarginLeft(8);
    titleLabel_->setGrow(1.0f);
    titleLabel_->setText(detail_.title);
    topBar_->addView(titleLabel_);

    auto* refreshBtn = new brls::Button();
    refreshBtn->setStyle(&brls::BUTTONSTYLE_BORDERLESS);
    refreshBtn->setText("刷新");
    refreshBtn->setFontSize(13);
    refreshBtn->setTextColor(nvgRGB(190, 192, 206));
    refreshBtn->registerClickAction([this](brls::View*) {
        playEpisode(currentEpisode_);
        return true;
    });
    topBar_->addView(refreshBtn);
    root->addView(topBar_);

    auto* mainRow = new brls::Box(brls::Axis::ROW);
    mainRow->setGrow(1.0f);

    auto* stageCol = new brls::Box(brls::Axis::COLUMN);
    stageCol->setGrow(1.0f);
    stageCol->setBackgroundColor(nvgRGB(0, 0, 0));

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

    hudBox_ = new brls::Box(brls::Axis::COLUMN);
    hudBox_->setPositionType(brls::PositionType::ABSOLUTE);
    hudBox_->setPositionTop(0);
    hudBox_->setPositionBottom(0);
    hudBox_->setPositionLeft(0);
    hudBox_->setPositionRight(0);
    hudBox_->setPadding(16);

    auto* hudTop = new brls::Box(brls::Axis::ROW);
    hudTop->setAlignItems(brls::AlignItems::CENTER);
    overlayTitle_ = new brls::Label();
    overlayTitle_->setFontSize(15);
    overlayTitle_->setGrow(1.0f);
    overlayTitle_->setSingleLine(true);
    overlayTitle_->setTextColor(nvgRGBA(255, 255, 255, 240));
    hudTop->addView(overlayTitle_);
    hudBox_->addView(hudTop);

    auto* centerSpacerTop = new brls::Box(brls::Axis::COLUMN);
    centerSpacerTop->setGrow(1.0f);
    hudBox_->addView(centerSpacerTop);

    auto* centerControls = new brls::Box(brls::Axis::ROW);
    centerControls->setAlignItems(brls::AlignItems::CENTER);
    centerControls->setJustifyContent(brls::JustifyContent::CENTER);

    auto* prevBtn = new brls::Button();
    prevBtn->setStyle(&brls::BUTTONSTYLE_DEFAULT);
    prevBtn->setText("上一集");
    prevBtn->setFontSize(13);
    prevBtn->setWidth(76);
    prevBtn->setHeight(44);
    prevBtn->setPadding(0);
    prevBtn->setCornerRadius(22);
    prevBtn->setBackgroundColor(nvgRGBA(18, 18, 24, 175));
    prevBtn->setTextColor(nvgRGB(255, 255, 255));
    prevBtn->registerClickAction([this](brls::View*) {
        if (currentEpisode_ > 1) playEpisode(currentEpisode_ - 1);
        return true;
    });
    centerControls->addView(prevBtn);

    playPauseBtn_ = new brls::Button();
    playPauseBtn_->setStyle(&brls::BUTTONSTYLE_DEFAULT);
    playPauseBtn_->setText("||");
    playPauseBtn_->setFontSize(22);
    playPauseBtn_->setWidth(68);
    playPauseBtn_->setHeight(68);
    playPauseBtn_->setPadding(0);
    playPauseBtn_->setCornerRadius(34);
    playPauseBtn_->setMarginLeft(20);
    playPauseBtn_->setMarginRight(20);
    playPauseBtn_->setBackgroundColor(nvgRGBA(18, 18, 24, 195));
    playPauseBtn_->setTextColor(nvgRGB(255, 255, 255));
    playPauseBtn_->registerClickAction([this](brls::View*) {
        MpvPlayer::instance().togglePause();
        updateHudText();
        return true;
    });
    centerControls->addView(playPauseBtn_);

    auto* nextBtn = new brls::Button();
    nextBtn->setStyle(&brls::BUTTONSTYLE_DEFAULT);
    nextBtn->setText("下一集");
    nextBtn->setFontSize(13);
    nextBtn->setWidth(76);
    nextBtn->setHeight(44);
    nextBtn->setPadding(0);
    nextBtn->setCornerRadius(22);
    nextBtn->setBackgroundColor(nvgRGBA(18, 18, 24, 175));
    nextBtn->setTextColor(nvgRGB(255, 255, 255));
    nextBtn->registerClickAction([this](brls::View*) {
        if (currentEpisode_ < static_cast<int>(detail_.episodes.size())) playEpisode(currentEpisode_ + 1);
        return true;
    });
    centerControls->addView(nextBtn);
    hudBox_->addView(centerControls);

    statusLabel_ = new brls::Label();
    statusLabel_->setFontSize(13);
    statusLabel_->setMarginTop(12);
    statusLabel_->setHorizontalAlign(brls::HorizontalAlign::CENTER);
    statusLabel_->setTextColor(nvgRGBA(225, 226, 236, 220));
    hudBox_->addView(statusLabel_);

    auto* centerSpacerBot = new brls::Box(brls::Axis::COLUMN);
    centerSpacerBot->setGrow(1.0f);
    hudBox_->addView(centerSpacerBot);

    auto* hudBottomPills = new brls::Box(brls::Axis::ROW);
    hudBottomPills->setAlignItems(brls::AlignItems::CENTER);
    auto* pillsSpacer = new brls::Box(brls::Axis::ROW);
    pillsSpacer->setGrow(1.0f);
    hudBottomPills->addView(pillsSpacer);

    danmakuBtn_ = new brls::Button();
    danmakuBtn_->setStyle(danmaku_.isEnabled() ? &brls::BUTTONSTYLE_PRIMARY : &brls::BUTTONSTYLE_DEFAULT);
    danmakuBtn_->setText(danmaku_.isEnabled() ? "弹 开" : "弹 关");
    danmakuBtn_->setTextColor(nvgRGB(255, 255, 255));
    danmakuBtn_->setCornerRadius(15);
    danmakuBtn_->setPadding(4, 12, 4, 12);
    danmakuBtn_->registerClickAction([this](brls::View*) {
        danmaku_.setEnabled(!danmaku_.isEnabled());
        auto p = LocalStore::instance().preferences();
        p.danmakuEnabled = danmaku_.isEnabled();
        LocalStore::instance().setPreferences(p);
        updateHudText();
        return true;
    });
    hudBottomPills->addView(danmakuBtn_);

    speedBtn_ = new brls::Button();
    speedBtn_->setStyle(&brls::BUTTONSTYLE_DEFAULT);
    speedBtn_->setText("1.0x");
    speedBtn_->setTextColor(nvgRGB(255, 255, 255));
    speedBtn_->setBackgroundColor(nvgRGBA(20, 20, 28, 195));
    speedBtn_->setCornerRadius(15);
    speedBtn_->setPadding(4, 12, 4, 12);
    speedBtn_->setMarginLeft(8);
    speedBtn_->registerClickAction([this](brls::View*) {
        cycleSpeed();
        return true;
    });
    hudBottomPills->addView(speedBtn_);

    qualityBtn_ = new brls::Button();
    qualityBtn_->setStyle(&brls::BUTTONSTYLE_DEFAULT);
    qualityBtn_->setText(std::to_string(currentQuality_) + "P");
    qualityBtn_->setTextColor(nvgRGB(255, 255, 255));
    qualityBtn_->setBackgroundColor(nvgRGBA(20, 20, 28, 195));
    qualityBtn_->setCornerRadius(15);
    qualityBtn_->setPadding(4, 12, 4, 12);
    qualityBtn_->setMarginLeft(8);
    qualityBtn_->registerClickAction([this](brls::View*) {
        cycleQuality();
        return true;
    });
    hudBottomPills->addView(qualityBtn_);

    fillBtn_ = new brls::Button();
    fillBtn_->setStyle(&brls::BUTTONSTYLE_DEFAULT);
    fillBtn_->setText("适应");
    fillBtn_->setTextColor(nvgRGB(255, 255, 255));
    fillBtn_->setBackgroundColor(nvgRGBA(20, 20, 28, 195));
    fillBtn_->setCornerRadius(15);
    fillBtn_->setPadding(4, 12, 4, 12);
    fillBtn_->setMarginLeft(8);
    fillBtn_->registerClickAction([this](brls::View*) {
        cycleFillMode();
        return true;
    });
    hudBottomPills->addView(fillBtn_);

    fullscreenBtn_ = new brls::Button();
    fullscreenBtn_->setStyle(&brls::BUTTONSTYLE_DEFAULT);
    fullscreenBtn_->setText("全屏");
    fullscreenBtn_->setTextColor(nvgRGB(255, 255, 255));
    fullscreenBtn_->setBackgroundColor(nvgRGBA(20, 20, 28, 195));
    fullscreenBtn_->setCornerRadius(15);
    fullscreenBtn_->setPadding(4, 12, 4, 12);
    fullscreenBtn_->setMarginLeft(8);
    fullscreenBtn_->registerClickAction([this](brls::View*) {
        toggleFullscreen();
        return true;
    });
    hudBottomPills->addView(fullscreenBtn_);

    hudBox_->addView(hudBottomPills);
    stage->addView(hudBox_);
    stageCol->addView(stage);

    auto* progressBar = new brls::Box(brls::Axis::ROW);
    progressBar->setHeight(36);
    progressBar->setPadding(0, 14, 0, 14);
    progressBar->setBackgroundColor(nvgRGB(10, 10, 14));
    progressBar->setAlignItems(brls::AlignItems::CENTER);

    curTimeLabel_ = new brls::Label();
    curTimeLabel_->setFontSize(12);
    curTimeLabel_->setWidth(46);
    curTimeLabel_->setTextColor(nvgRGB(220, 222, 232));
    curTimeLabel_->setText("0:00");
    progressBar->addView(curTimeLabel_);

    progressTrack_ = new brls::Box(brls::Axis::ROW);
    progressTrack_->setGrow(1.0f);
    progressTrack_->setHeight(4);
    progressTrack_->setCornerRadius(2);
    progressTrack_->setBackgroundColor(nvgRGBA(255, 255, 255, 65));
    progressTrack_->setAlignItems(brls::AlignItems::CENTER);

    progressFill_ = new brls::Box(brls::Axis::ROW);
    progressFill_->setWidth(1);
    progressFill_->setHeight(4);
    progressFill_->setCornerRadius(2);
    progressFill_->setBackgroundColor(nvgRGB(255, 31, 56));
    progressTrack_->addView(progressFill_);

    progressThumb_ = new brls::Box(brls::Axis::ROW);
    progressThumb_->setWidth(12);
    progressThumb_->setHeight(12);
    progressThumb_->setCornerRadius(6);
    progressThumb_->setMarginLeft(-6);
    progressThumb_->setBackgroundColor(nvgRGB(255, 31, 56));
    progressTrack_->addView(progressThumb_);
    progressBar->addView(progressTrack_);

    durTimeLabel_ = new brls::Label();
    durTimeLabel_->setFontSize(12);
    durTimeLabel_->setWidth(46);
    durTimeLabel_->setHorizontalAlign(brls::HorizontalAlign::RIGHT);
    durTimeLabel_->setTextColor(nvgRGB(180, 182, 196));
    durTimeLabel_->setText("0:00");
    progressBar->addView(durTimeLabel_);

    stageCol->addView(progressBar);
    mainRow->addView(stageCol);

    sidePanel_ = new brls::Box(brls::Axis::COLUMN);
    sidePanel_->setWidth(332);
    sidePanel_->setPadding(16);
    sidePanel_->setBackgroundColor(nvgRGB(16, 17, 24));

    auto* seasonTitle = new brls::Label();
    seasonTitle->setText("系列多季");
    seasonTitle->setFontSize(14);
    seasonTitle->setTextColor(nvgRGB(244, 244, 247));
    sidePanel_->addView(seasonTitle);

    auto* seasonScroll = new brls::HScrollingFrame();
    seasonScroll->setHeight(46);
    seasonScroll->setMarginTop(8);
    seasonRow_ = new brls::Box(brls::Axis::ROW);
    seasonRow_->setAlignItems(brls::AlignItems::CENTER);
    seasonScroll->setContentView(seasonRow_);
    sidePanel_->addView(seasonScroll);

    auto* epHeaderRow = new brls::Box(brls::Axis::ROW);
    epHeaderRow->setMarginTop(14);
    epHeaderRow->setAlignItems(brls::AlignItems::CENTER);
    epHeaderLabel_ = new brls::Label();
    epHeaderLabel_->setFontSize(16);
    epHeaderLabel_->setGrow(1.0f);
    epHeaderLabel_->setTextColor(nvgRGB(244, 244, 247));
    epHeaderRow->addView(epHeaderLabel_);

    auto* orderBtn = new brls::Button();
    orderBtn->setStyle(&brls::BUTTONSTYLE_BORDERLESS);
    orderBtn->setText("正/倒序");
    orderBtn->setFontSize(12);
    orderBtn->setTextColor(nvgRGB(255, 77, 100));
    orderBtn->setPadding(4, 8, 4, 8);
    orderBtn->registerClickAction([this](brls::View*) {
        reverseOrder_ = !reverseOrder_;
        refreshSidePanel();
        return true;
    });
    epHeaderRow->addView(orderBtn);
    sidePanel_->addView(epHeaderRow);

    auto* rangeRow = new brls::Box(brls::Axis::ROW);
    rangeRow->setMarginTop(10);
    rangeRow->setAlignItems(brls::AlignItems::CENTER);
    auto* prevPage = new brls::Button();
    prevPage->setStyle(&brls::BUTTONSTYLE_BORDERLESS);
    prevPage->setText("<");
    prevPage->setTextColor(nvgRGB(220, 222, 232));
    prevPage->setPadding(2, 10, 2, 10);
    prevPage->registerClickAction([this](brls::View*) {
        if (epPage_ > 0) {
            --epPage_;
            refreshSidePanel();
        }
        return true;
    });
    rangeRow->addView(prevPage);

    epRangeLabel_ = new brls::Label();
    epRangeLabel_->setFontSize(13);
    epRangeLabel_->setGrow(1.0f);
    epRangeLabel_->setHorizontalAlign(brls::HorizontalAlign::CENTER);
    epRangeLabel_->setTextColor(nvgRGB(210, 212, 224));
    rangeRow->addView(epRangeLabel_);

    auto* nextPage = new brls::Button();
    nextPage->setStyle(&brls::BUTTONSTYLE_BORDERLESS);
    nextPage->setText(">");
    nextPage->setTextColor(nvgRGB(220, 222, 232));
    nextPage->setPadding(2, 10, 2, 10);
    nextPage->registerClickAction([this](brls::View*) {
        int maxPage = std::max(0, (static_cast<int>(detail_.episodes.size()) - 1) / kEpsPerPage);
        if (epPage_ < maxPage) {
            ++epPage_;
            refreshSidePanel();
        }
        return true;
    });
    rangeRow->addView(nextPage);
    sidePanel_->addView(rangeRow);

    auto* epScroll = new brls::ScrollingFrame();
    epScroll->setGrow(1.0f);
    epScroll->setMarginTop(10);
    epGridBox_ = new brls::Box(brls::Axis::COLUMN);
    epScroll->setContentView(epGridBox_);
    sidePanel_->addView(epScroll);

    mainRow->addView(sidePanel_);
    root->addView(mainRow);

    root->registerAction("播放/暂停", brls::ControllerButton::BUTTON_A, [this](brls::View*) {
        MpvPlayer::instance().togglePause();
        updateHudText();
        return true;
    });
    root->registerAction("返回", brls::ControllerButton::BUTTON_B, [this](brls::View*) {
        if (fullscreen_) {
            toggleFullscreen();
        } else {
            brls::Application::popActivity();
        }
        return true;
    });
    root->registerAction("弹幕", brls::ControllerButton::BUTTON_X, [this](brls::View*) {
        danmaku_.setEnabled(!danmaku_.isEnabled());
        updateHudText();
        return true;
    });
    root->registerAction("控条", brls::ControllerButton::BUTTON_Y, [this](brls::View*) {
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
    root->registerAction("全屏", brls::ControllerButton::BUTTON_BACK, [this](brls::View*) {
        toggleFullscreen();
        return true;
    });

    auto alive = alive_;
    MpvPlayer::instance().setOnEndOfFile([this, alive]() {
        if (!alive->load()) return;
        if (directLocalFile_.empty() &&
            LocalStore::instance().preferences().autoAdvance &&
            currentEpisode_ < static_cast<int>(detail_.episodes.size())) {
            brls::sync([this, alive]() {
                if (alive->load()) playEpisode(currentEpisode_ + 1);
            });
        }
    });

    tickTimer_.setCallback([this]() { onFrameTick(); });
    tickTimer_.start(100);

    refreshSidePanel();
    playEpisode(currentEpisode_);
    return root;
}

void PlayerActivity::onFrameTick() {
    int64_t pos = MpvPlayer::instance().positionMs();
    int64_t dur = MpvPlayer::instance().durationMs();
    curTimeLabel_->setText(formatMs(pos));
    durTimeLabel_->setText(formatMs(dur));
    float trackW = progressTrack_->getWidth();
    if (trackW > 4.0f && dur > 0) {
        float ratio = std::max(0.0f, std::min(1.0f, static_cast<float>(pos) / static_cast<float>(dur)));
        progressFill_->setWidth(std::max(2.0f, trackW * ratio));
    }
    danmaku_.loadWindowAsync(pos);
    danmakuOverlay_->updateItems(danmaku_.activeAt(pos));
    std::string err = MpvPlayer::instance().lastError();
    if (!err.empty()) {
        statusLabel_->setText(err);
        statusLabel_->setVisibility(brls::Visibility::VISIBLE);
    } else if (MpvPlayer::instance().hasVideoFrame()) {
        statusLabel_->setText("");
        statusLabel_->setVisibility(brls::Visibility::GONE);
    }
    playPauseBtn_->setText(MpvPlayer::instance().isPaused() ? "▶" : "||");
}

void PlayerActivity::refreshSidePanel() {
    seasonRow_->clearViews();
    if (detail_.seasons.empty()) {
        auto* sBtn = new brls::Button();
        sBtn->setStyle(&brls::BUTTONSTYLE_PRIMARY);
        sBtn->setText("▶ 第 1 季");
        sBtn->setTextColor(nvgRGB(255, 255, 255));
        sBtn->setPadding(4, 12, 4, 12);
        sBtn->setCornerRadius(10);
        seasonRow_->addView(sBtn);
    } else {
        for (const auto& s : detail_.seasons) {
            auto* sBtn = new brls::Button();
            bool sel = s.isSelected;
            sBtn->setStyle(sel ? &brls::BUTTONSTYLE_PRIMARY : &brls::BUTTONSTYLE_DEFAULT);
            sBtn->setText(sel ? ("▶ " + s.seasonName) : s.seasonName);
            sBtn->setTextColor(sel ? nvgRGB(255, 255, 255) : nvgRGB(210, 212, 224));
            sBtn->setPadding(4, 12, 4, 12);
            sBtn->setMarginRight(8);
            sBtn->setCornerRadius(10);
            if (!sel && !s.dramaId.empty()) {
                std::string nextId = s.dramaId;
                std::string nextName = s.seasonName;
                sBtn->registerClickAction([nextId, nextName](brls::View*) {
                    brls::Application::pushActivity(new DetailActivity(nextId, nextName));
                    return true;
                });
            }
            seasonRow_->addView(sBtn);
        }
    }

    int total = static_cast<int>(detail_.episodes.size());
    epHeaderLabel_->setText("选集 · " + std::to_string(total) + "集");
    int startIdx = epPage_ * kEpsPerPage;
    int endIdx = std::min(total, startIdx + kEpsPerPage);
    epRangeLabel_->setText(total > 0 ? ("第 " + std::to_string(startIdx + 1) + " - " + std::to_string(endIdx) + " 集")
                                     : "暂无分集");

    epGridBox_->clearViews();
    std::vector<EpisodeInfo> slice;
    for (int i = startIdx; i < endIdx; ++i) slice.push_back(detail_.episodes[i]);
    if (reverseOrder_) std::reverse(slice.begin(), slice.end());

    const int cols = 3;
    brls::Box* row = nullptr;
    for (size_t i = 0; i < slice.size(); ++i) {
        if (i % cols == 0) {
            row = new brls::Box(brls::Axis::ROW);
            row->setMarginBottom(10);
            epGridBox_->addView(row);
        }
        bool isCur = (slice[i].index == currentEpisode_);
        auto* btn = new brls::Button();
        btn->setStyle(&brls::BUTTONSTYLE_DEFAULT);
        btn->setText(std::to_string(slice[i].index));
        btn->setWidth(92);
        btn->setHeight(48);
        btn->setMarginRight(10);
        btn->setCornerRadius(10);
        btn->setBackgroundColor(isCur ? nvgRGB(38, 22, 28) : nvgRGB(24, 25, 34));
        btn->setTextColor(nvgRGB(244, 244, 247));
        btn->setBorderThickness(isCur ? 2.0f : 1.0f);
        btn->setBorderColor(isCur ? nvgRGB(255, 31, 56) : nvgRGBA(255, 255, 255, 24));
        int epIdx = slice[i].index;
        btn->registerClickAction([this, epIdx](brls::View*) {
            playEpisode(epIdx);
            return true;
        });
        row->addView(btn);
    }
}

void PlayerActivity::playEpisode(int episodeIndex) {
    saveProgress();
    currentEpisode_ = episodeIndex;
    epPage_ = (episodeIndex - 1) / kEpsPerPage;
    refreshSidePanel();
    updateHudText();

    if (!directLocalFile_.empty()) {
        statusLabel_->setText("正在加载本地验证视频...");
        MpvPlayer::instance().load(directLocalFile_, {}, 0);
        danmaku_.reset(detail_.id + "_ep" + std::to_string(episodeIndex));
        return;
    }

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
    EpisodeInfo nextEpCopy;
    bool hasNextEp = false;
    for (const auto& ep : detail_.episodes) {
        if (ep.index == epCopy.index + 1) {
            nextEpCopy = ep;
            hasNextEp = true;
            break;
        }
    }
    int quality = currentQuality_;
    std::string dramaId = detail_.id;
    int myGen = requestGen_->fetch_add(1) + 1;
    auto alive = alive_;
    auto reqGen = requestGen_;
    std::thread([this, alive, reqGen, myGen, epCopy, nextEpCopy, hasNextEp, quality, dramaId, resumePos]() {
        if (!alive->load() || reqGen->load() != myGen) return;
        std::string playTarget;
        PlayResult play;
        auto pre = PlaybackPreloader::instance().take(dramaId, epCopy.index);
        if (pre.has_value()) {
            play = pre->playResult;
            playTarget = pre->localFilePath;
        } else {
            play = CoreEngine::instance().resolvePlayback(epCopy.flag, epCopy.rawUrl, quality, dramaId);
        }
        if (!alive->load() || reqGen->load() != myGen) return;
        if (play.url.empty()) {
            brls::sync([this, alive, reqGen, myGen, play]() {
                if (!alive->load() || reqGen->load() != myGen) return;
                statusLabel_->setText("解析失败: " + (play.error.empty() ? "未知错误" : play.error));
            });
            return;
        }
        if (playTarget.empty() && play.isEncrypted()) {
            brls::sync([this, alive, reqGen, myGen]() {
                if (!alive->load() || reqGen->load() != myGen) return;
                statusLabel_->setText("正在执行 CENC 流式解密...");
            });
            std::string err;
            playTarget = CencDecryptor::fetchAndDecryptToCache(
                play.url, play.headers, play.decryptionKey,
                dramaId + "_" + std::to_string(epCopy.index) + "_" + std::to_string(quality),
                nullptr, &err);
            if (!alive->load() || reqGen->load() != myGen) return;
            if (playTarget.empty()) {
                brls::sync([this, alive, reqGen, myGen, err]() {
                    if (!alive->load() || reqGen->load() != myGen) return;
                    statusLabel_->setText("解密失败: " + err);
                });
                return;
            }
        }
        if (playTarget.empty()) playTarget = play.url;

        brls::sync([this, alive, reqGen, myGen, play, playTarget, resumePos]() {
            if (!alive->load() || reqGen->load() != myGen) return;
            currentPlay_ = play;
            danmaku_.reset(play.danmakuId);
            danmaku_.loadWindowAsync(resumePos);
            MpvPlayer::instance().load(playTarget, play.isEncrypted() ? std::map<std::string, std::string>{} : play.headers, resumePos);
            statusLabel_->setText(play.isEncrypted() ? "CENC 已解密 · 硬解播放中" : "在线硬解播放中");
            updateHudText();
        });

        if (hasNextEp && alive->load() && reqGen->load() == myGen) {
            PlaybackPreloader::instance().preloadAsync(dramaId, nextEpCopy, quality);
        }
    }).detach();
}

void PlayerActivity::saveProgress() {
    if (!directLocalFile_.empty()) return;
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

void PlayerActivity::toggleFullscreen() {
    fullscreen_ = !fullscreen_;
    topBar_->setVisibility(fullscreen_ ? brls::Visibility::GONE : brls::Visibility::VISIBLE);
    sidePanel_->setVisibility(fullscreen_ ? brls::Visibility::GONE : brls::Visibility::VISIBLE);
    fullscreenBtn_->setText(fullscreen_ ? "窗口" : "全屏");
}

void PlayerActivity::updateHudText() {
    titleLabel_->setText(detail_.title);
    overlayTitle_->setText(detail_.title + " · 第 " + std::to_string(currentEpisode_) + " 集");
    danmakuBtn_->setStyle(danmaku_.isEnabled() ? &brls::BUTTONSTYLE_PRIMARY : &brls::BUTTONSTYLE_DEFAULT);
    danmakuBtn_->setText(danmaku_.isEnabled() ? "弹 开" : "弹 关");
    speedBtn_->setText(formatSpeed(MpvPlayer::instance().speed()));
    qualityBtn_->setText(std::to_string(currentQuality_) + "P");
    if (fillBtn_) {
        std::string m = MpvPlayer::instance().fillMode();
        fillBtn_->setText(m == "cover" ? "铺满" : (m == "fill" ? "拉伸" : "适应"));
    }
}
#endif

}
