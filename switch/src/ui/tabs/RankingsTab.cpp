#include "ui/tabs/RankingsTab.hpp"

#include <thread>
#include <unordered_set>

#include "app/AppTheme.hpp"
#include "core/engine/CoreEngine.hpp"
#include "ui/activities/DetailActivity.hpp"

namespace thl {

#ifdef THL_HAVE_BOREALIS
namespace {

constexpr size_t kTargetRankingBatch = 20;
constexpr int kMaxRankingPagesPerBatch = 3;
constexpr float kAutoLoadThresholdPx = 280.0f;

struct RankingBatchResult {
    std::vector<RankingItem> items;
    int lastPage = 1;
    bool hasMore = false;
};

RankingBatchResult fetchRankingBatch(const std::string& boardId,
                                     int startPage,
                                     const std::unordered_set<std::string>& existingIds,
                                     const std::shared_ptr<std::atomic<bool>>& alive,
                                     const std::shared_ptr<std::atomic<int>>& reqGen,
                                     int myGen) {
    RankingBatchResult out;
    out.lastPage = startPage;
    std::unordered_set<std::string> seen = existingIds;
    int page = std::max(1, startPage);
    bool hasMore = true;

    for (int step = 0; step < kMaxRankingPagesPerBatch && out.items.size() < kTargetRankingBatch && hasMore; ++step) {
        if (!alive->load() || reqGen->load() != myGen) break;
        auto res = CoreEngine::instance().getRankings(boardId, page);
        out.lastPage = page;
        hasMore = res.hasMore;
        size_t addedInPage = 0;
        for (const auto& item : res.items) {
            std::string key = item.dramaId.empty() ? item.title : item.dramaId;
            if (!key.empty() && seen.insert(key).second) {
                out.items.push_back(item);
                ++addedInPage;
            }
        }
        if (res.items.empty() || addedInPage == 0) {
            if (res.items.empty()) hasMore = false;
            break;
        }
        ++page;
    }
    out.hasMore = hasMore;
    return out;
}

}

RankingsTab::RankingsTab() : brls::Box(brls::Axis::COLUMN) {
    setGrow(1.0f);
    setPadding(16);

    auto* boardScroll = new brls::HScrollingFrame();
    boardScroll->setHeight(52);
    boardBar_ = new brls::Box(brls::Axis::ROW);
    boardBar_->setAlignItems(brls::AlignItems::CENTER);
    boardScroll->setContentView(boardBar_);
    addView(boardScroll);

    contentScroll_ = new brls::ScrollingFrame();
    contentScroll_->setGrow(1.0f);
    contentScroll_->setMarginTop(12);
    innerBox_ = new brls::Box(brls::Axis::COLUMN);
    listBox_ = new brls::Box(brls::Axis::COLUMN);
    innerBox_->addView(listBox_);
    statusLabel_ = new brls::Label();
    statusLabel_->setMarginTop(12);
    statusLabel_->setMarginBottom(20);
    statusLabel_->setHorizontalAlign(brls::HorizontalAlign::CENTER);
    statusLabel_->setText("加载榜单中...");
    innerBox_->addView(statusLabel_);
    contentScroll_->setContentView(innerBox_);
    addView(contentScroll_);

    scrollCheckTimer_.setCallback([this]() { checkAutoLoad(); });
    scrollCheckTimer_.start(150);

    loadBoards();
}

RankingsTab::~RankingsTab() {
    alive_->store(false);
    requestGen_->fetch_add(1);
    scrollCheckTimer_.stop();
}

void RankingsTab::checkAutoLoad() {
    if (!alive_->load() || loading_ || !hasMore_ || seenIds_.empty()) return;
    if (!contentScroll_ || !innerBox_) return;
    float viewH = contentScroll_->getHeight();
    float contentH = innerBox_->getHeight();
    if (viewH <= 0.0f || contentH <= 0.0f) return;
    float offsetY = contentScroll_->getContentOffsetY();
    if (contentH <= viewH || offsetY + viewH >= contentH - kAutoLoadThresholdPx) {
        loadNextPage();
    }
}

void RankingsTab::loadBoards() {
    auto alive = alive_;
    std::thread([this, alive]() {
        auto boards = CoreEngine::instance().getRankingBoards();
        brls::sync([this, alive, boards]() {
            if (!alive->load()) return;
            boards_ = boards;
            if (activeBoardId_.empty() && !boards_.empty()) {
                activeBoardId_ = boards_.front().boardId;
            }
            renderBoardButtons();
            if (!boards_.empty()) {
                selectBoard(boards_.front().boardId);
            } else {
                statusLabel_->setText("暂无榜单数据");
            }
        });
    }).detach();
}

void RankingsTab::renderBoardButtons() {
    boardBar_->clearViews();
    for (const auto& b : boards_) {
        auto* btn = new brls::Button();
        bool active = (b.boardId == activeBoardId_);
        btn->setStyle(active ? &brls::BUTTONSTYLE_PRIMARY : &brls::BUTTONSTYLE_DEFAULT);
        btn->setText(b.title);
        btn->setTextColor(active ? nvgRGBA(255, 255, 255, 255) : nvgRGBA(220, 220, 230, 255));
        btn->setMarginRight(10);
        btn->setPadding(6, 20, 6, 20);
        btn->setCornerRadius(18);
        std::string bid = b.boardId;
        btn->registerClickAction([this, bid](brls::View*) {
            selectBoard(bid);
            return true;
        });
        boardBar_->addView(btn);
    }
}

void RankingsTab::selectBoard(const std::string& boardId) {
    activeBoardId_ = boardId;
    currentPage_ = 0;
    renderedCount_ = 0;
    hasMore_ = true;
    seenIds_.clear();
    if (contentScroll_) contentScroll_->setContentOffsetY(0, false);
    renderBoardButtons();
    statusLabel_->setText("加载排行榜...");
    loading_ = true;
    auto alive = alive_;
    auto reqGen = requestGen_;
    int myGen = reqGen->fetch_add(1) + 1;
    std::unordered_set<std::string> emptySet;
    std::thread([this, alive, reqGen, myGen, boardId, emptySet]() {
        auto batch = fetchRankingBatch(boardId, 1, emptySet, alive, reqGen, myGen);
        brls::sync([this, alive, reqGen, myGen, boardId, batch]() {
            if (!alive->load() || reqGen->load() != myGen || boardId != activeBoardId_) return;
            loading_ = false;
            currentPage_ = batch.lastPage;
            hasMore_ = batch.hasMore;
            appendRankingItems(batch.items, true);
            statusLabel_->setText(batch.items.empty() ? "暂无榜单数据" : (hasMore_ ? "下滑自动加载更多" : "已加载全部"));
        });
    }).detach();
}

void RankingsTab::loadNextPage() {
    if (loading_ || !hasMore_) return;
    loading_ = true;
    int startPage = currentPage_ + 1;
    std::string boardId = activeBoardId_;
    auto existingIds = seenIds_;
    auto alive = alive_;
    auto reqGen = requestGen_;
    int myGen = reqGen->load();
    statusLabel_->setText("正在加载更多...");
    std::thread([this, alive, reqGen, myGen, boardId, startPage, existingIds]() {
        auto batch = fetchRankingBatch(boardId, startPage, existingIds, alive, reqGen, myGen);
        brls::sync([this, alive, reqGen, myGen, boardId, batch]() {
            if (!alive->load() || reqGen->load() != myGen || boardId != activeBoardId_) return;
            loading_ = false;
            currentPage_ = batch.lastPage;
            hasMore_ = batch.hasMore && !batch.items.empty();
            appendRankingItems(batch.items, false);
            statusLabel_->setText(hasMore_ ? "下滑自动加载更多" : "已加载全部");
        });
    }).detach();
}

void RankingsTab::appendRankingItems(const std::vector<RankingItem>& items, bool clearFirst) {
    if (clearFirst) {
        listBox_->clearViews();
        seenIds_.clear();
        renderedCount_ = 0;
    }
    const auto& pal = AppTheme::instance().palette();
    for (const auto& item : items) {
        std::string key = item.dramaId.empty() ? item.title : item.dramaId;
        if (!key.empty()) seenIds_.insert(key);
        int displayRank = ++renderedCount_;

        auto* row = new brls::Box(brls::Axis::ROW);
        row->setPadding(12);
        row->setMarginBottom(8);
        row->setCornerRadius(12);
        row->setBackgroundColor(nvgRGBA(pal.bgCard.r, pal.bgCard.g, pal.bgCard.b, 255));
        row->setAlignItems(brls::AlignItems::CENTER);
        row->setFocusable(true);

        auto* rank = new brls::Label();
        rank->setText(std::to_string(displayRank));
        rank->setFontSize(22);
        rank->setWidth(48);
        rank->setTextColor(displayRank <= 3
                               ? nvgRGBA(pal.accentRed.r, pal.accentRed.g, pal.accentRed.b, 255)
                               : nvgRGBA(pal.textSecondary.r, pal.textSecondary.g, pal.textSecondary.b, 255));
        row->addView(rank);

        auto* info = new brls::Box(brls::Axis::COLUMN);
        info->setGrow(1.0f);
        auto* title = new brls::Label();
        title->setText(item.title);
        title->setFontSize(17);
        info->addView(title);
        auto* sub = new brls::Label();
        sub->setText((item.remarks.empty() ? "热播短剧" : item.remarks) +
                     (item.heat.empty() ? "" : (" · 热度 " + item.heat)));
        sub->setFontSize(13);
        sub->setTextColor(nvgRGBA(pal.textSecondary.r, pal.textSecondary.g, pal.textSecondary.b, 255));
        info->addView(sub);
        row->addView(info);

        std::string did = item.dramaId;
        std::string dtitle = item.title;
        row->registerClickAction([did, dtitle](brls::View*) {
            brls::Application::pushActivity(new DetailActivity(did, dtitle));
            return true;
        });
        listBox_->addView(row);
    }
}
#endif

}
