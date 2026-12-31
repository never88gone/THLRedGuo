#include "ui/tabs/HomeTab.hpp"

#include <thread>

#include "app/AppTheme.hpp"
#include "core/engine/CoreEngine.hpp"
#include "ui/activities/DetailActivity.hpp"
#include "ui/activities/SourcesActivity.hpp"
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
    inner->setAlignItems(brls::AlignItems::STRETCH);
    gridBox_ = new brls::Box(brls::Axis::COLUMN);
    inner->addView(gridBox_);

    auto* footer = new brls::Box(brls::Axis::COLUMN);
    footer->setAlignItems(brls::AlignItems::CENTER);
    footer->setMarginTop(24);

    statusLabel_ = new brls::Label();
    statusLabel_->setFontSize(15);
    statusLabel_->setHorizontalAlign(brls::HorizontalAlign::CENTER);
    statusLabel_->setText("正在加载分类...");
    footer->addView(statusLabel_);

    importBtn_ = new brls::Button();
    importBtn_->setStyle(&brls::BUTTONSTYLE_PRIMARY);
    importBtn_->setText("前往数据源管理");
    importBtn_->setTextColor(nvgRGBA(255, 255, 255, 255));
    importBtn_->setPadding(10, 28, 10, 28);
    importBtn_->setMarginTop(18);
    importBtn_->setCornerRadius(12);
    importBtn_->setVisibility(brls::Visibility::GONE);
    importBtn_->registerClickAction([](brls::View*) {
        brls::Application::pushActivity(new SourcesActivity());
        return true;
    });
    footer->addView(importBtn_);

    moreBtn_ = new brls::Button();
    moreBtn_->setStyle(&brls::BUTTONSTYLE_DEFAULT);
    moreBtn_->setText("加载更多");
    moreBtn_->setPadding(10, 28, 10, 28);
    moreBtn_->setMarginTop(14);
    moreBtn_->setCornerRadius(12);
    moreBtn_->setVisibility(brls::Visibility::GONE);
    moreBtn_->registerClickAction([this](brls::View*) {
        loadNextPage();
        return true;
    });
    footer->addView(moreBtn_);

    inner->addView(footer);
    contentScroll->setContentView(inner);
    addView(contentScroll);

    loadInitial();
}

void HomeTab::loadInitial() {
    if (!CoreEngine::instance().isReady()) {
        categories_ = {{"", "全部"}};
        activeTypeId_ = "";
        renderCategories();
        statusLabel_->setText("当前未加载数据源，请先在「数据源管理」中导入 .js 插件");
        importBtn_->setVisibility(brls::Visibility::VISIBLE);
        moreBtn_->setVisibility(brls::Visibility::GONE);
        return;
    }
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
    for (const auto& c : categories_) {
        auto* btn = new brls::Button();
        bool isActive = (c.id == activeTypeId_);
        btn->setStyle(isActive ? &brls::BUTTONSTYLE_PRIMARY : &brls::BUTTONSTYLE_DEFAULT);
        btn->setText(c.name);
        btn->setTextColor(isActive ? nvgRGBA(255, 255, 255, 255) : nvgRGBA(220, 220, 230, 255));
        btn->setMarginRight(10);
        btn->setPadding(6, 20, 6, 20);
        btn->setCornerRadius(18);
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
    if (!CoreEngine::instance().isReady()) {
        statusLabel_->setText("当前未加载数据源，请先在「数据源管理」中导入 .js 插件");
        importBtn_->setVisibility(brls::Visibility::VISIBLE);
        moreBtn_->setVisibility(brls::Visibility::GONE);
        return;
    }
    importBtn_->setVisibility(brls::Visibility::GONE);
    moreBtn_->setVisibility(brls::Visibility::GONE);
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
            moreBtn_->setVisibility(!result.first.empty() && hasMore_ ? brls::Visibility::VISIBLE : brls::Visibility::GONE);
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
            moreBtn_->setVisibility(hasMore_ ? brls::Visibility::VISIBLE : brls::Visibility::GONE);
        });
    }).detach();
}

void HomeTab::appendDramaCards(const std::vector<DramaItem>& items, bool clearFirst) {
    if (clearFirst) gridBox_->clearViews();
    const int cols = 6;
    brls::Box* row = nullptr;
    for (size_t i = 0; i < items.size(); ++i) {
        if (i % cols == 0) {
            row = new brls::Box(brls::Axis::ROW);
            row->setMarginBottom(16);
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
