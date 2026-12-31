#pragma once

#ifdef THL_HAVE_BOREALIS
#include <borealis.hpp>
#endif

namespace thl {

#ifdef THL_HAVE_BOREALIS
class AccountActivity : public brls::Activity {
public:
    ~AccountActivity() override;
    brls::View* createContentView() override;

private:
    void refresh();
    brls::Label* infoLabel_ = nullptr;
    brls::Label* pairLabel_ = nullptr;
};
#else
class AccountActivity {};
#endif

}
