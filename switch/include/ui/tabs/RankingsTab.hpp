#pragma once

#include <atomic>
#include <memory>
#include <string>
#include <unordered_set>
#include <vector>

#include "models/Category.hpp"

#ifdef THL_HAVE_BOREALIS
#include <borealis.hpp>
#endif

namespace thl {

#ifdef THL_HAVE_BOREALIS
class RankingsTab : public brls::Box {
public:
    RankingsTab();
    ~RankingsTab() override;
    void loadBoards();
    void selectBoard(const std::string& boardId);
    void loadNextPage();

private:
    void renderBoardButtons();
    void appendRankingItems(const std::vector<RankingItem>& items, bool clearFirst);
    void checkAutoLoad();

    brls::Box* boardBar_ = nullptr;
    brls::ScrollingFrame* contentScroll_ = nullptr;
    brls::Box* innerBox_ = nullptr;
    brls::Box* listBox_ = nullptr;
    brls::Label* statusLabel_ = nullptr;
    brls::RepeatingTimer scrollCheckTimer_;

    std::vector<RankingBoard> boards_;
    std::unordered_set<std::string> seenIds_;
    std::string activeBoardId_;
    int currentPage_ = 0;
    int renderedCount_ = 0;
    bool hasMore_ = true;
    bool loading_ = false;
    std::shared_ptr<std::atomic<bool>> alive_ = std::make_shared<std::atomic<bool>>(true);
    std::shared_ptr<std::atomic<int>> requestGen_ = std::make_shared<std::atomic<int>>(0);
};
#else
class RankingsTab { public: void loadBoards() {} };
#endif

}
