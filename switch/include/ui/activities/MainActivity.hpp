#pragma once

#ifdef THL_HAVE_BOREALIS
#include <borealis.hpp>
#endif

namespace thl {

#ifdef THL_HAVE_BOREALIS
class MainActivity : public brls::Activity {
public:
    brls::View* createContentView() override;
};
#else
class MainActivity {};
#endif

}
