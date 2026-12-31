#pragma once

#include <string>

#ifdef THL_HAVE_BOREALIS
#include <borealis.hpp>
#endif

namespace thl {

#ifdef THL_HAVE_BOREALIS
class AnchorActivity : public brls::Activity {
public:
    explicit AnchorActivity(std::string userId);
    brls::View* createContentView() override;

private:
    std::string userId_;
};
#else
class AnchorActivity {
public:
    explicit AnchorActivity(std::string) {}
};
#endif

}
