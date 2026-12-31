#pragma once

#include <string>
#include <vector>

#include "models/Drama.hpp"

#ifdef THL_HAVE_BOREALIS
#include <borealis.hpp>
#endif

namespace thl {

#ifdef THL_HAVE_BOREALIS
class FeedTab : public brls::Box {
public:
    FeedTab();
    void loadFeed(bool reset);

private:
    brls::Box* listBox_ = nullptr;
    brls::Label* statusLabel_ = nullptr;
    int page_ = 1;
    std::string session_;
};
#else
class FeedTab { public: void loadFeed(bool) {} };
#endif

}
