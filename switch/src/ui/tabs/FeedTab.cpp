#include "ui/tabs/FeedTab.hpp"

#include <thread>

#include "core/engine/CoreEngine.hpp"
#include "ui/activities/DetailActivity.hpp"
#include "ui/components/DramaCard.hpp"

namespace thl {

#ifdef THL_HAVE_BOREALIS
FeedTab::FeedTab() : brls::Box(brls::Axis::COLUMN) {
    setGrow(1.0f);
    setPadding(16);

    auto* header = new brls::Box(brls::Axis::ROW);
    header->setAlignItems(brls::AlignItems::CENTER);
    auto* title = new brls::Label();
    title->setText("推荐短视频与精选剧");
    title->setFontSize(20);
    title->setGrow(1.0f);
    header->addView(title);

    auto* refreshBtn = new brls::Button();
    refreshBtn->setText("换一批");
    refreshBtn->registerClickAction([this](brls::View*) {
        loadFeed(true);
        return true;
    });
    header->addView(refreshBtn);
    addView(header);

    auto* scroll = new brls::ScrollingFrame();
    scroll->setGrow(1.0f);
    scroll->setMarginTop(12);
    auto* inner = new brls::Box(brls::Axis::COLUMN);
    listBox_ = new brls::Box(brls::Axis::COLUMN);
    inner->addView(listBox_);
    statusLabel_ = new brls::Label();
    statusLabel_->setText("正在获取推荐...");
    statusLabel_->setHorizontalAlign(brls::HorizontalAlign::CENTER);
    inner->addView(statusLabel_);
    scroll->setContentView(inner);
    addView(scroll);

    loadFeed(true);
}

void FeedTab::loadFeed(bool reset) {
    if (reset) {
        page_ = 1;
        session_.clear();
    } else {
        ++page_;
    }
    int pg = page_;
    std::string sess = session_;
    std::thread([this, pg, reset, sess]() {
        auto items = CoreEngine::instance().getFeedDramas(pg, sess);
        brls::sync([this, items, reset]() {
            if (reset) listBox_->clearViews();
            const int cols = 5;
            brls::Box* row = nullptr;
            for (size_t i = 0; i < items.size(); ++i) {
                if (i % cols == 0) {
                    row = new brls::Box(brls::Axis::ROW);
                    row->setMarginBottom(14);
                    listBox_->addView(row);
                }
                auto* card = new DramaCard(items[i], [](const DramaItem& d) {
                    brls::Application::pushActivity(new DetailActivity(d.id, d.title));
                });
                card->setMarginRight(12);
                row->addView(card);
            }
            statusLabel_->setText(items.empty() ? "暂无推荐内容" : "点击卡片进入详情或播放");
        });
    }).detach();
}
#endif

}
