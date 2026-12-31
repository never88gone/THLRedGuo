#pragma once

#include <string>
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
    void loadBoards();
    void selectBoard(const std::string& boardId);

private:
    brls::Box* boardBar_ = nullptr;
    brls::Box* listBox_ = nullptr;
    brls::Label* statusLabel_ = nullptr;
    std::vector<RankingBoard> boards_;
    std::string activeBoardId_;
};
#else
class RankingsTab { public: void loadBoards() {} };
#endif

}
