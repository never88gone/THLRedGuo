#pragma once

#include <string>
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
    void loadInitial();
    void selectCategory(const std::string& typeId);
    void loadNextPage();

private:
    void renderCategories();
    void appendDramaCards(const std::vector<DramaItem>& items, bool clearFirst);

    brls::Box* categoryBar_ = nullptr;
    brls::Box* gridBox_ = nullptr;
    brls::Label* statusLabel_ = nullptr;
    brls::Button* moreBtn_ = nullptr;
    brls::Button* importBtn_ = nullptr;
    std::vector<CategoryItem> categories_;
    std::string activeTypeId_;
    int currentPage_ = 1;
    bool hasMore_ = true;
    bool loading_ = false;
};
#else
class HomeTab { public: void loadInitial() {} };
#endif

}
