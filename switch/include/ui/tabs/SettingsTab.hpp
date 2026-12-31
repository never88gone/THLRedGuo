#pragma once

#ifdef THL_HAVE_BOREALIS
#include <borealis.hpp>
#endif

namespace thl {

#ifdef THL_HAVE_BOREALIS
class SettingsTab : public brls::Box {
public:
    SettingsTab();
};
#else
class SettingsTab {};
#endif

}
