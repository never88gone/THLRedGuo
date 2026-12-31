#include "ui/tabs/HomeTab.hpp"

#include <thread>
#include <unordered_set>

#include "app/AppTheme.hpp"
#include "core/engine/CoreEngine.hpp"
#include "ui/activities/DetailActivity.hpp"
#include "ui/activities/SourcesActivity.hpp"
#include "ui/components/DramaCard.hpp"

namespace thl {

#ifdef THL_HAVE_BOREALIS
namespace {

constexpr int kGridCols = 6;
constexpr size_t kTargetBatchSize = 24;
constexpr int kMaxPagesPerBatch = 4;
constexpr float kAutoLoadThresholdPx = 280.0f;

struct CategoryBatchResult {
    std::vector<DramaItem> items;
    int lastPage = 1;
    bool hasMore = false;
};

CategoryBatchResult fetchCategoryBatch(const std::string& typeId,
                                       int startPage,
                                       const std::unordered_set<std::string>& existingIds,
                                       const std::shared_ptr<std::atomic<bool>>& alive,
                                       const std::shared_ptr<std::atomic<int>>& reqGen,
                                       int myGen) {
    CategoryBatchResult out;
    out.lastPage = startPage;
    std::unordered_set<std::string> seen = existingIds;
    int page = std::max(1, startPage);
    bool hasMore = true;

    for (int step = 0; step < kMaxPagesPerBatch && out.items.size() < kTargetBatchSize && hasMore; ++step) {
        if (!alive->load() || reqGen->load() != myGen) break;
        auto res = CoreEngine::instance().loadCategoryDramas(typeId, page);
        out.lastPage = page;
        hasMore = res.second;
        size_t addedInPage = 0;
        for (const auto& d : res.first) {
            std::string key = d.id.empty() ? d.title : d.id;
            if (!key.empty() && seen.insert(key).second) {
                out.items.push_back(d);
                ++addedInPage;
            }
        }
        if (res.first.empty() || addedInPage == 0) {
            if (res.first.empty()) hasMore = false;
            break;
        }
        ++page;
    }
    out.hasMore = hasMore;
    return out;
}

}

HomeTab::HomeTab() : brls::Box(brls::Axis::COLUMN) {
    setGrow(1.0f);
    setPadding(16);

    auto* catScroll = new brls::HScrollingFrame();
    catScroll->setHeight(52);
    categoryBar_ = new brls::Box(brls::Axis::ROW);
    categoryBar_->setAlignItems(brls::AlignItems::CENTER);
    catScroll->setContentView(categoryBar_);
    addView(catScroll);

    contentScroll_ = new brls::ScrollingFrame();
    contentScroll_->setGrow(1.0f);
    contentScroll_->setMarginTop(12);

    innerBox_ = new brls::Box(brls::Axis::COLUMN);
    innerBox_->setAlignItems(brls::AlignItems::STRETCH);
    gridBox_ = new brls::Box(brls::Axis::COLUMN);
    innerBox_->addView(gridBox_);

    auto* footer = new brls::Box(brls::Axis::COLUMN);
    footer->setAlignItems(brls::AlignItems::CENTER);
    footer->setMarginTop(24);
    footer->setMarginBottom(24);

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
    moreBtn_->getFocusEvent()->subscribe([this](brls::View*) {
        if (!loading_ && hasMore_) loadNextPage();
    });
    footer->addView(moreBtn_);

    innerBox_->addView(footer);
    contentScroll_->setContentView(innerBox_);
    addView(contentScroll_);

    scrollCheckTimer_.setCallback([this]() { checkAutoLoad(); });
    scrollCheckTimer_.start(150);

    loadInitial();
}

HomeTab::~HomeTab() {
    alive_->store(false);
    requestGen_->fetch_add(1);
    scrollCheckTimer_.stop();
}

void HomeTab::checkAutoLoad() {
    if (!alive_->load() || loading_ || !hasMore_ || loadedIds_.empty()) return;
    if (!contentScroll_ || !innerBox_) return;
    float viewH = contentScroll_->getHeight();
    float contentH = innerBox_->getHeight();
    if (viewH <= 0.0f || contentH <= 0.0f) return;
    float offsetY = contentScroll_->getContentOffsetY();
    if (contentH <= viewH || offsetY + viewH >= contentH - kAutoLoadThresholdPx) {
        loadNextPage();
    }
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
    auto alive = alive_;
    auto reqGen = requestGen_;
    int myGen = reqGen->fetch_add(1) + 1;
    std::thread([this, alive, reqGen, myGen]() {
        auto cats = CoreEngine::instance().getCategories();
        brls::sync([this, alive, reqGen, myGen, cats]() {
            if (!alive->load() || reqGen->load() != myGen) return;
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
    currentPage_ = 0;
    hasMore_ = true;
    loadedIds_.clear();
    if (contentScroll_) contentScroll_->setContentOffsetY(0, false);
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
    auto alive = alive_;
    auto reqGen = requestGen_;
    int myGen = reqGen->fetch_add(1) + 1;
    std::unordered_set<std::string> emptySet;
    std::thread([this, alive, reqGen, myGen, typeId, emptySet]() {
        auto batch = fetchCategoryBatch(typeId, 1, emptySet, alive, reqGen, myGen);
        brls::sync([this, alive, reqGen, myGen, typeId, batch]() {
            if (!alive->load() || reqGen->load() != myGen || typeId != activeTypeId_) return;
            loading_ = false;
            currentPage_ = batch.lastPage;
            hasMore_ = batch.hasMore;
            appendDramaCards(batch.items, true);
            if (batch.items.empty()) {
                statusLabel_->setText("暂无内容");
            } else {
                statusLabel_->setText(hasMore_ ? "下滑自动加载更多" : "已加载全部");
            }
            moreBtn_->setVisibility(!batch.items.empty() && hasMore_ ? brls::Visibility::VISIBLE : brls::Visibility::GONE);
        });
    }).detach();
}

void HomeTab::loadNextPage() {
    if (loading_ || !hasMore_ || !CoreEngine::instance().isReady()) return;
    loading_ = true;
    int startPage = currentPage_ + 1;
    std::string tid = activeTypeId_;
    auto existingIds = loadedIds_;
    auto alive = alive_;
    auto reqGen = requestGen_;
    int myGen = reqGen->load();
    statusLabel_->setText("正在加载更多...");
    moreBtn_->setVisibility(brls::Visibility::GONE);
    std::thread([this, alive, reqGen, myGen, tid, startPage, existingIds]() {
        auto batch = fetchCategoryBatch(tid, startPage, existingIds, alive, reqGen, myGen);
        brls::sync([this, alive, reqGen, myGen, tid, batch]() {
            if (!alive->load() || reqGen->load() != myGen || tid != activeTypeId_) return;
            loading_ = false;
            currentPage_ = batch.lastPage;
            hasMore_ = batch.hasMore && !batch.items.empty();
            appendDramaCards(batch.items, false);
            statusLabel_->setText(hasMore_ ? "下滑自动加载更多" : "已加载全部");
            moreBtn_->setVisibility(hasMore_ ? brls::Visibility::VISIBLE : brls::Visibility::GONE);
        });
    }).detach();
}

void HomeTab::appendDramaCards(const std::vector<DramaItem>& items, bool clearFirst) {
    if (clearFirst) {
        gridBox_->clearViews();
        currentRow_ = nullptr;
        currentRowCount_ = 0;
        loadedIds_.clear();
    }
    for (const auto& item : items) {
        std::string key = item.id.empty() ? item.title : item.id;
        if (!key.empty()) loadedIds_.insert(key);
        if (!currentRow_ || currentRowCount_ >= kGridCols) {
            currentRow_ = new brls::Box(brls::Axis::ROW);
            currentRow_->setMarginBottom(16);
            gridBox_->addView(currentRow_);
            currentRowCount_ = 0;
        }
        auto* card = new DramaCard(item, [](const DramaItem& d) {
            brls::Application::pushActivity(new DetailActivity(d.id, d.title));
        });
        card->setMarginRight(12);
        currentRow_->addView(card);
        ++currentRowCount_;
    }
}
#endif

}
