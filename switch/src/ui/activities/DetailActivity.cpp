#include "ui/activities/DetailActivity.hpp"

#include <algorithm>
#include <thread>

#include "app/AppTheme.hpp"
#include "core/download/DownloadManager.hpp"
#include "core/engine/CoreEngine.hpp"
#include "core/image/ImageCacheService.hpp"
#include "core/storage/LocalStore.hpp"
#include "ui/activities/PlayerActivity.hpp"

namespace thl {

#ifdef THL_HAVE_BOREALIS
DetailActivity::DetailActivity(std::string dramaId, std::string title)
    : dramaId_(std::move(dramaId)), initialTitle_(std::move(title)) {}

DetailActivity::~DetailActivity() {
    alive_->store(false);
    posterGen_->fetch_add(1);
}

brls::View* DetailActivity::createContentView() {
    auto* scroll = new brls::ScrollingFrame();
    rootBox_ = new brls::Box(brls::Axis::COLUMN);
    rootBox_->setPadding(24);
    auto* loading = new brls::Label();
    loading->setText("正在加载《" + initialTitle_ + "》详情...");
    loading->setFontSize(18);
    rootBox_->addView(loading);
    scroll->setContentView(rootBox_);

    scroll->registerAction("返回", brls::ControllerButton::BUTTON_B, [](brls::View*) {
        brls::Application::popActivity();
        return true;
    });

    loadDetail();
    return scroll;
}

void DetailActivity::loadDetail() {
    std::string id = dramaId_;
    auto alive = alive_;
    std::thread([this, alive, id]() {
        bool ok = false;
        DramaDetail d = CoreEngine::instance().getDramaDetail(id, &ok);
        if (ok) {
            d.seasons = CoreEngine::instance().getSeriesSeasons(id);
        }
        brls::sync([this, alive, d, ok]() {
            if (!alive->load()) return;
            if (!ok) {
                rootBox_->clearViews();
                auto* err = new brls::Label();
                err->setText("加载详情失败，请按 B 返回重试");
                rootBox_->addView(err);
                return;
            }
            detail_ = d;
            renderDetail();
        });
    }).detach();
}

void DetailActivity::renderDetail() {
    int myPosterGen = posterGen_->fetch_add(1) + 1;
    rootBox_->clearViews();
    const auto& pal = AppTheme::instance().palette();

    auto* hero = new brls::Box(brls::Axis::ROW);
    hero->setMarginBottom(20);

    auto* poster = new brls::Image();
    poster->setWidth(200);
    poster->setHeight(280);
    poster->setCornerRadius(14);
    poster->setScalingType(brls::ImageScalingType::FILL);
    hero->addView(poster);
    if (!detail_.coverUrl.empty()) {
        std::string url = detail_.coverUrl;
        auto alive = alive_;
        auto pGen = posterGen_;
        std::thread([poster, alive, pGen, myPosterGen, url]() {
            std::string local = ImageCacheService::instance().resolveLocalPath(url);
            if (local.empty() || !alive->load() || pGen->load() != myPosterGen) return;
            DecodedImage webp = ImageCacheService::instance().resolveDecodedRgba(url);
            brls::sync([poster, alive, pGen, myPosterGen, local, webp]() {
                if (!alive->load() || pGen->load() != myPosterGen) return;
                if (webp.valid()) {
                    NVGcontext* vg = brls::Application::getNVGContext();
                    if (vg) {
                        int tex = nvgCreateImageRGBA(vg, webp.width, webp.height, 0, webp.rgba.data());
                        if (tex > 0) {
                            poster->innerSetImage(tex);
                            return;
                        }
                    }
                }
                poster->setImageFromFile(local);
            });
        }).detach();
    }

    auto* meta = new brls::Box(brls::Axis::COLUMN);
    meta->setMarginLeft(24);
    meta->setGrow(1.0f);

    auto* title = new brls::Label();
    title->setText(detail_.title);
    title->setFontSize(26);
    meta->addView(title);

    auto* sub = new brls::Label();
    std::string kind = detail_.contentTypeLabel();
    sub->setText((kind.empty() ? detail_.displayCategory() : kind) +
                 " · 共 " + std::to_string(detail_.episodeCount) + " 集" +
                 (detail_.remarks.empty() ? "" : (" · " + detail_.remarks)));
    sub->setFontSize(15);
    sub->setMarginTop(8);
    sub->setTextColor(nvgRGBA(pal.textSecondary.r, pal.textSecondary.g, pal.textSecondary.b, 255));
    meta->addView(sub);

    auto* intro = new brls::Label();
    intro->setText(detail_.intro.empty() ? "暂无简介" : detail_.intro);
    intro->setFontSize(14);
    intro->setMarginTop(12);
    intro->setGrow(1.0f);
    meta->addView(intro);

    auto* actions = new brls::Box(brls::Axis::ROW);
    actions->setMarginTop(16);

    auto* playBtn = new brls::Button();
    int resumeEp = detail_.lastWatchEpisode > 0 ? detail_.lastWatchEpisode : 1;
    playBtn->setText(detail_.lastWatchEpisode > 0 ? ("继续播放 第" + std::to_string(resumeEp) + "集") : "立即播放");
    playBtn->setBackgroundColor(nvgRGBA(pal.accentRed.r, pal.accentRed.g, pal.accentRed.b, 255));
    playBtn->setTextColor(nvgRGBA(255, 255, 255, 255));
    playBtn->setMarginRight(12);
    playBtn->registerClickAction([this, resumeEp](brls::View*) {
        brls::Application::pushActivity(new PlayerActivity(detail_, resumeEp));
        return true;
    });
    actions->addView(playBtn);

    auto* favBtn = new brls::Button();
    favBtn->setText(detail_.isFavorited ? "已收藏" : "收藏追剧");
    favBtn->setMarginRight(12);
    favBtn->registerClickAction([this, favBtn](brls::View*) {
        detail_.isFavorited = !detail_.isFavorited;
        LocalStore::instance().setFollowed(detail_.id, detail_.isFavorited, &detail_);
        favBtn->setText(detail_.isFavorited ? "已收藏" : "收藏追剧");
        brls::Application::notify(detail_.isFavorited ? "已加入收藏" : "已取消收藏");
        return true;
    });
    actions->addView(favBtn);

    auto* dlBtn = new brls::Button();
    dlBtn->setText("范围下载");
    dlBtn->setMarginRight(12);
    dlBtn->registerClickAction([this](brls::View*) {
        int total = static_cast<int>(detail_.episodes.size());
        if (total <= 0) return true;
        EpisodeRangeSelection range{1, std::min(total, 50)};
        if (total > EpisodeRangeSelection::kBatchLimit) {
            brls::Application::notify("共 " + std::to_string(total) + " 集，超过500集将自动分批加入队列");
        }
        int added = DownloadManager::instance().enqueueRange(detail_, range, LocalStore::instance().preferences().preferredQuality);
        brls::Application::notify("已添加 " + std::to_string(added) + " 集到离线下载队列");
        return true;
    });
    actions->addView(dlBtn);

    auto* sortBtn = new brls::Button();
    sortBtn->setText(reverseOrder_ ? "正序" : "倒序");
    sortBtn->registerClickAction([this](brls::View*) {
        reverseOrder_ = !reverseOrder_;
        renderDetail();
        return true;
    });
    actions->addView(sortBtn);

    meta->addView(actions);
    hero->addView(meta);
    rootBox_->addView(hero);

    if (!detail_.seasons.empty()) {
        auto* seasonRow = new brls::Box(brls::Axis::ROW);
        seasonRow->setMarginBottom(16);
        for (const auto& s : detail_.seasons) {
            auto* sBtn = new brls::Button();
            sBtn->setText(s.seasonName);
            sBtn->setMarginRight(8);
            if (s.isSelected) {
                sBtn->setBackgroundColor(nvgRGBA(pal.accentRed.r, pal.accentRed.g, pal.accentRed.b, 255));
            }
            std::string nextId = s.dramaId;
            std::string nextName = s.seasonName;
            sBtn->registerClickAction([nextId, nextName](brls::View*) {
                brls::Application::pushActivity(new DetailActivity(nextId, nextName));
                return true;
            });
            seasonRow->addView(sBtn);
        }
        rootBox_->addView(seasonRow);
    }

    auto* epHeader = new brls::Label();
    epHeader->setText("选集（" + std::to_string(detail_.episodes.size()) + "）");
    epHeader->setFontSize(18);
    epHeader->setMarginBottom(10);
    rootBox_->addView(epHeader);

    auto eps = detail_.episodes;
    if (reverseOrder_) std::reverse(eps.begin(), eps.end());
    const int cols = 8;
    brls::Box* row = nullptr;
    for (size_t i = 0; i < eps.size(); ++i) {
        if (i % cols == 0) {
            row = new brls::Box(brls::Axis::ROW);
            row->setMarginBottom(8);
            rootBox_->addView(row);
        }
        auto* btn = new brls::Button();
        btn->setText(std::to_string(eps[i].index));
        btn->setWidth(110);
        btn->setHeight(44);
        btn->setMarginRight(8);
        if (eps[i].index == detail_.lastWatchEpisode) {
            btn->setBackgroundColor(nvgRGBA(pal.accentRed.r, pal.accentRed.g, pal.accentRed.b, 220));
        }
        int epIdx = eps[i].index;
        btn->registerClickAction([this, epIdx](brls::View*) {
            brls::Application::pushActivity(new PlayerActivity(detail_, epIdx));
            return true;
        });
        row->addView(btn);
    }
}
#endif

}
