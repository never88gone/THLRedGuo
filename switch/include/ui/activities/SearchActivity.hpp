#pragma once

#include <string>

#ifdef THL_HAVE_BOREALIS
#include <borealis.hpp>
#endif

namespace thl {

#ifdef THL_HAVE_BOREALIS
class SearchActivity : public brls::Activity {
public:
    brls::View* createContentView() override;

private:
    void runSearch(const std::string& keyword);
    brls::Box* resultsBox_ = nullptr;
    brls::Label* statusLabel_ = nullptr;
};
#else
class SearchActivity {};
#endif

}
