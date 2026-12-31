#pragma once

#ifdef THL_HAVE_BOREALIS
#include <borealis.hpp>
#endif

namespace thl {

#ifdef THL_HAVE_BOREALIS
class DownloadsActivity : public brls::Activity {
public:
    brls::View* createContentView() override;

private:
    void refresh();
    brls::Box* listBox_ = nullptr;
};
#else
class DownloadsActivity {};
#endif

}
