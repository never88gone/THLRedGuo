#include "ui/tabs/RankingsTab.hpp"

#include <thread>

#include "app/AppTheme.hpp"
#include "core/engine/CoreEngine.hpp"
#include "ui/activities/DetailActivity.hpp"

namespace thl {

#ifdef THL_HAVE_BOREALIS
RankingsTab::RankingsTab() : brls::Box(brls::Axis::COLUMN) {
    setGrow(1.0f);
    setPadding(16);

    auto* boardScroll = new brls::HScrollingFrame();
    boardScroll->setHeight(52);
    boardBar_ = new brls::Box(brls::Axis::ROW);
    boardBar_->setAlignItems(brls::AlignItems::CENTER);
    boardScroll->setContentView(boardBar_);
    addView(boardScroll);

    auto* scroll = new brls::ScrollingFrame();
    scroll->setGrow(1.0f);
    scroll->setMarginTop(12);
    auto* inner = new brls::Box(brls::Axis::COLUMN);
    listBox_ = new brls::Box(brls::Axis::COLUMN);
    inner->addView(listBox_);
    statusLabel_ = new brls::Label();
    statusLabel_->setText("加载榜单中...");
    inner->addView(statusLabel_);
    scroll->setContentView(inner);
    addView(scroll);

    loadBoards();
}

void RankingsTab::loadBoards() {
    std::thread([this]() {
        auto boards = CoreEngine::instance().getRankingBoards();
        brls::sync([this, boards]() {
            boards_ = boards;
            if (activeBoardId_.empty() && !boards_.empty()) {
                activeBoardId_ = boards_.front().boardId;
            }
            boardBar_->clearViews();
            for (const auto& b : boards_) {
                auto* btn = new brls::Button();
                btn->setStyle(b.boardId == activeBoardId_ ? &brls::BUTTONSTYLE_PRIMARY : &brls::BUTTONSTYLE_DEFAULT);
                btn->setText(b.title);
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
            if (!boards_.empty()) {
                selectBoard(boards_.front().boardId);
            }
        });
    }).detach();
}

void RankingsTab::selectBoard(const std::string& boardId) {
    activeBoardId_ = boardId;
    statusLabel_->setText("加载排行榜...");
    std::thread([this, boardId]() {
        auto page = CoreEngine::instance().getRankings(boardId, 1);
        brls::sync([this, boardId, page]() {
            if (boardId != activeBoardId_) return;
            listBox_->clearViews();
            const auto& pal = AppTheme::instance().palette();
            for (const auto& item : page.items) {
                auto* row = new brls::Box(brls::Axis::ROW);
                row->setPadding(12);
                row->setMarginBottom(8);
                row->setCornerRadius(12);
                row->setBackgroundColor(nvgRGBA(pal.bgCard.r, pal.bgCard.g, pal.bgCard.b, 255));
                row->setAlignItems(brls::AlignItems::CENTER);
                row->setFocusable(true);

                auto* rank = new brls::Label();
                rank->setText(std::to_string(item.rank));
                rank->setFontSize(22);
                rank->setWidth(48);
                rank->setTextColor(item.rank <= 3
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
            statusLabel_->setText(page.items.empty() ? "暂无榜单数据" : "");
        });
    }).detach();
}
#endif

}
