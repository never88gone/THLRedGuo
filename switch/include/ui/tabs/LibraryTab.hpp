#pragma once

#ifdef THL_HAVE_BOREALIS
#include <borealis.hpp>
#endif

namespace thl {

#ifdef THL_HAVE_BOREALIS
class LibraryTab : public brls::Box {
public:
    LibraryTab();
    void refresh();

private:
    brls::Box* sectionBox_ = nullptr;
    int activeMode_ = 0;
};
#else
class LibraryTab { public: void refresh() {} };
#endif

}
