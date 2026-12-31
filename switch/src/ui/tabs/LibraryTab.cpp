#include "ui/tabs/LibraryTab.hpp"

#include "app/AppTheme.hpp"
#include "core/download/DownloadManager.hpp"
#include "core/privacy/PrivacyLockService.hpp"
#include "core/storage/LocalStore.hpp"
#include "ui/activities/DetailActivity.hpp"
#include "ui/activities/DownloadsActivity.hpp"
#include "ui/components/DramaCard.hpp"

namespace thl {

#ifdef THL_HAVE_BOREALIS
LibraryTab::LibraryTab(int initialMode) : brls::Box(brls::Axis::COLUMN), activeMode_(initialMode) {
    setGrow(1.0f);
    setPadding(16);

    auto* bar = new brls::Box(brls::Axis::ROW);
    bar->setMarginBottom(12);
    auto makeBtn = [&](const std::string& label, int mode) {
        auto* btn = new brls::Button();
        btn->setText(label);
        btn->setMarginRight(10);
        btn->registerClickAction([this, mode](brls::View*) {
            activeMode_ = mode;
            refresh();
            return true;
        });
        bar->addView(btn);
    };
    makeBtn("追剧收藏", 0);
    makeBtn("观看历史", 1);
    makeBtn("私密剧库", 2);

    auto* dlBtn = new brls::Button();
    dlBtn->setText("离线下载管理");
    dlBtn->registerClickAction([](brls::View*) {
        brls::Application::pushActivity(new DownloadsActivity());
        return true;
    });
    bar->addView(dlBtn);
    addView(bar);

    auto* scroll = new brls::ScrollingFrame();
    scroll->setGrow(1.0f);
    sectionBox_ = new brls::Box(brls::Axis::COLUMN);
    scroll->setContentView(sectionBox_);
    addView(scroll);

    refresh();
}

void LibraryTab::refresh() {
    sectionBox_->clearViews();
    const auto& pal = AppTheme::instance().palette();
    auto& store = LocalStore::instance();

    if (activeMode_ == 2 && PrivacyLockService::instance().isEnabled() && !PrivacyLockService::instance().isUnlocked()) {
        auto* lockLabel = new brls::Label();
        lockLabel->setText("私密剧库已锁定，请在“设置 → 隐私锁”中验证 PIN 后查看。");
        lockLabel->setFontSize(16);
        sectionBox_->addView(lockLabel);
        return;
    }

    if (activeMode_ == 0 || activeMode_ == 2) {
        auto ids = activeMode_ == 0 ? store.follows() : store.privateDramaIds();
        if (ids.empty()) {
            auto* empty = new brls::Label();
            empty->setText(activeMode_ == 0 ? "暂无收藏剧集" : "暂无私密剧集");
            sectionBox_->addView(empty);
            return;
        }
        const int cols = 5;
        brls::Box* row = nullptr;
        for (size_t i = 0; i < ids.size(); ++i) {
            DramaItem d = store.findDrama(ids[i]);
            if (d.id.empty()) { d.id = ids[i]; d.title = ids[i]; }
            if (i % cols == 0) {
                row = new brls::Box(brls::Axis::ROW);
                row->setMarginBottom(14);
                sectionBox_->addView(row);
            }
            auto* card = new DramaCard(d, [](const DramaItem& item) {
                brls::Application::pushActivity(new DetailActivity(item.id, item.title));
            });
            card->setMarginRight(12);
            row->addView(card);
        }
        return;
    }

    auto hist = store.history();
    if (hist.empty()) {
        auto* empty = new brls::Label();
        empty->setText("暂无观看历史");
        sectionBox_->addView(empty);
        return;
    }
    for (const auto& h : hist) {
        auto* row = new brls::Box(brls::Axis::ROW);
        row->setPadding(12);
        row->setMarginBottom(8);
        row->setCornerRadius(10);
        row->setBackgroundColor(nvgRGBA(pal.bgCard.r, pal.bgCard.g, pal.bgCard.b, 255));
        row->setFocusable(true);
        auto* lbl = new brls::Label();
        int sec = static_cast<int>(h.positionMs / 1000);
        lbl->setText(h.title + " · 看到第 " + std::to_string(h.episode) + " 集 (" +
                     std::to_string(sec / 60) + ":" + (sec % 60 < 10 ? "0" : "") + std::to_string(sec % 60) + ")");
        lbl->setFontSize(15);
        row->addView(lbl);
        std::string did = h.dramaId;
        std::string title = h.title;
        row->registerClickAction([did, title](brls::View*) {
            brls::Application::pushActivity(new DetailActivity(did, title));
            return true;
        });
        sectionBox_->addView(row);
    }
}
#endif

}
