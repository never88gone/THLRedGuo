#pragma once

#include <atomic>
#include <memory>
#include <string>
#include <unordered_set>
#include <vector>

#include "models/Category.hpp"
#include "models/Drama.hpp"

#ifdef THL_HAVE_BOREALIS
#include <borealis.hpp>
#endif

namespace thl {

#ifdef THL_HAVE_BOREALIS
class HomeTab : public brls::Box {
public:
    HomeTab();
    ~HomeTab() override;
    void loadInitial();
    void selectCategory(const std::string& typeId);
    void loadNextPage();

private:
    void renderCategories();
    void appendDramaCards(const std::vector<DramaItem>& items, bool clearFirst);
    void checkAutoLoad();

    brls::Box* categoryBar_ = nullptr;
    brls::ScrollingFrame* contentScroll_ = nullptr;
    brls::Box* innerBox_ = nullptr;
    brls::Box* gridBox_ = nullptr;
    brls::Box* currentRow_ = nullptr;
    size_t currentRowCount_ = 0;
    brls::Label* statusLabel_ = nullptr;
    brls::Button* moreBtn_ = nullptr;
    brls::Button* importBtn_ = nullptr;
    brls::RepeatingTimer scrollCheckTimer_;

    std::vector<CategoryItem> categories_;
    std::unordered_set<std::string> loadedIds_;
    std::string activeTypeId_;
    int currentPage_ = 1;
    bool hasMore_ = true;
    bool loading_ = false;
    std::shared_ptr<std::atomic<bool>> alive_ = std::make_shared<std::atomic<bool>>(true);
    std::shared_ptr<std::atomic<int>> requestGen_ = std::make_shared<std::atomic<int>>(0);
};
#else
class HomeTab { public: void loadInitial() {} };
#endif

}
