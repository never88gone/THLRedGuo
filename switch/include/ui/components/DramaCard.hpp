#pragma once

#include <functional>
#include <string>

#include "models/Drama.hpp"

#ifdef THL_HAVE_BOREALIS
#include <borealis.hpp>
#endif

namespace thl {

#ifdef THL_HAVE_BOREALIS
class DramaCard : public brls::Box {
public:
    explicit DramaCard(const DramaItem& item, std::function<void(const DramaItem&)> onSelect = nullptr);
    void setDrama(const DramaItem& item);

private:
    DramaItem item_;
    std::function<void(const DramaItem&)> onSelect_;
    brls::Image* coverImage_ = nullptr;
    brls::Label* titleLabel_ = nullptr;
    brls::Label* metaLabel_ = nullptr;
    brls::Box* badgeBox_ = nullptr;
    brls::Label* badgeLabel_ = nullptr;
};
#else
class DramaCard {
public:
    explicit DramaCard(const DramaItem& item, std::function<void(const DramaItem&)> = nullptr) : item_(item) {}
    const DramaItem& item() const { return item_; }
private:
    DramaItem item_;
};
#endif

}
