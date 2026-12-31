#include "ui/tabs/HomeTab.hpp"

#include <thread>

#include "app/AppTheme.hpp"
#include "core/engine/CoreEngine.hpp"
#include "ui/activities/DetailActivity.hpp"
#include "ui/components/DramaCard.hpp"

namespace thl {

#ifdef THL_HAVE_BOREALIS
HomeTab::HomeTab() : brls::Box(brls::Axis::COLUMN) {
    setGrow(1.0f);
    setPadding(16);

    auto* catScroll = new brls::HScrollingFrame();
    catScroll->setHeight(52);
    categoryBar_ = new brls::Box(brls::Axis::ROW);
    categoryBar_->setAlignItems(brls::AlignItems::CENTER);
    catScroll->setContentView(categoryBar_);
    addView(catScroll);

    auto* contentScroll = new brls::ScrollingFrame();
    contentScroll->setGrow(1.0f);
    contentScroll->setMarginTop(12);

    auto* inner = new brls::Box(brls::Axis::COLUMN);
    gridBox_ = new brls::Box(brls::Axis::COLUMN);
    inner->addView(gridBox_);

    statusLabel_ = new brls::Label();
    statusLabel_->setFontSize(14);
    statusLabel_->setMarginTop(12);
    statusLabel_->setHorizontalAlign(brls::HorizontalAlign::CENTER);
    statusLabel_->setText("正在加载分类...");
    inner->addView(statusLabel_);

    auto* moreBtn = new brls::Button();
    moreBtn->setText("加载更多");
    moreBtn->setMarginTop(12);
    moreBtn->registerClickAction([this](brls::View*) {
        loadNextPage();
        return true;
    });
    inner->addView(moreBtn);

    contentScroll->setContentView(inner);
    addView(contentScroll);

    loadInitial();
}

void HomeTab::loadInitial() {
    std::thread([this]() {
        auto cats = CoreEngine::instance().getCategories();
        brls::sync([this, cats]() {
            categories_ = cats;
            if (categories_.empty()) {
                categories_.push_back({"", "全部"});
            }
            renderCategories();
            selectCategory(categories_.front().id);
        });
    }).detach();
}

void HomeTab::renderCategories() {
    categoryBar_->clearViews();
    const auto& pal = AppTheme::instance().palette();
    for (const auto& c : categories_) {
        auto* btn = new brls::Button();
        btn->setText(c.name);
        btn->setMarginRight(10);
        btn->setHeight(38);
        btn->setCornerRadius(19);
        if (c.id == activeTypeId_) {
            btn->setBackgroundColor(nvgRGBA(pal.accentRed.r, pal.accentRed.g, pal.accentRed.b, 255));
            btn->setTextColor(nvgRGBA(255, 255, 255, 255));
        }
        std::string tid = c.id;
        btn->registerClickAction([this, tid](brls::View*) {
            selectCategory(tid);
            return true;
        });
        categoryBar_->addView(btn);
    }
}

void HomeTab::selectCategory(const std::string& typeId) {
    activeTypeId_ = typeId;
    currentPage_ = 1;
    hasMore_ = true;
    renderCategories();
    statusLabel_->setText("加载中...");
    loading_ = true;
    std::thread([this, typeId]() {
        auto result = CoreEngine::instance().loadCategoryDramas(typeId, 1);
        brls::sync([this, typeId, result]() {
            if (typeId != activeTypeId_) return;
            loading_ = false;
            hasMore_ = result.second;
            appendDramaCards(result.first, true);
            statusLabel_->setText(result.first.empty() ? "暂无内容" : (hasMore_ ? "下拉或点击加载更多" : "已加载全部"));
        });
    }).detach();
}

void HomeTab::loadNextPage() {
    if (loading_ || !hasMore_) return;
    loading_ = true;
    int next = currentPage_ + 1;
    std::string tid = activeTypeId_;
    statusLabel_->setText("加载更多中...");
    std::thread([this, tid, next]() {
        auto result = CoreEngine::instance().loadCategoryDramas(tid, next);
        brls::sync([this, tid, next, result]() {
            if (tid != activeTypeId_) return;
            loading_ = false;
            currentPage_ = next;
            hasMore_ = result.second;
            appendDramaCards(result.first, false);
            statusLabel_->setText(hasMore_ ? "下拉或点击加载更多" : "已加载全部");
        });
    }).detach();
}

void HomeTab::appendDramaCards(const std::vector<DramaItem>& items, bool clearFirst) {
    if (clearFirst) gridBox_->clearViews();
    const int cols = 5;
    brls::Box* row = nullptr;
    for (size_t i = 0; i < items.size(); ++i) {
        if (i % cols == 0) {
            row = new brls::Box(brls::Axis::ROW);
            row->setMarginBottom(14);
            gridBox_->addView(row);
        }
        auto* card = new DramaCard(items[i], [](const DramaItem& d) {
            brls::Application::pushActivity(new DetailActivity(d.id, d.title));
        });
        card->setMarginRight(12);
        row->addView(card);
    }
}
#endif

}
