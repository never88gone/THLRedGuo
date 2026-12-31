#pragma once

#include <string>
#include <vector>

#ifdef THL_HAVE_BOREALIS
#include <borealis.hpp>
#endif

namespace thl {

#ifdef THL_HAVE_BOREALIS
class MainActivity : public brls::Activity {
public:
    brls::View* createContentView() override;
    void switchTab(int index);

private:
    brls::Box* navBox_ = nullptr;
    brls::Box* contentHost_ = nullptr;
    brls::Button* sourceBtn_ = nullptr;
    std::vector<brls::Box*> navItems_;
    int activeTab_ = 0;
};
#else
class MainActivity {};
#endif

}
