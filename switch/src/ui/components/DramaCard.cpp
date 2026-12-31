#include "ui/components/DramaCard.hpp"

#include <thread>

#include "app/AppTheme.hpp"
#include "core/image/ImageCacheService.hpp"

namespace thl {

#ifdef THL_HAVE_BOREALIS
DramaCard::DramaCard(const DramaItem& item, std::function<void(const DramaItem&)> onSelect)
    : brls::Box(brls::Axis::COLUMN), item_(item), onSelect_(std::move(onSelect)) {
    const auto& pal = AppTheme::instance().palette();
    setWidth(210);
    setHeight(330);
    setPadding(8);
    setCornerRadius(14);
    setBackgroundColor(nvgRGBA(pal.bgCard.r, pal.bgCard.g, pal.bgCard.b, pal.bgCard.a));
    setFocusable(true);
    setAlignItems(brls::AlignItems::STRETCH);

    auto* posterBox = new brls::Box(brls::Axis::COLUMN);
    posterBox->setWidth(194);
    posterBox->setHeight(252);
    posterBox->setCornerRadius(10);
    posterBox->setClipsToBounds(true);

    coverImage_ = new brls::Image();
    coverImage_->setWidth(194);
    coverImage_->setHeight(252);
    coverImage_->setScalingType(brls::ImageScalingType::FILL);
    posterBox->addView(coverImage_);

    badgeBox_ = new brls::Box(brls::Axis::ROW);
    badgeBox_->setBackgroundColor(nvgRGBA(pal.accentRed.r, pal.accentRed.g, pal.accentRed.b, 225));
    badgeBox_->setCornerRadius(6);
    badgeBox_->setPadding(2, 6, 2, 6);
    badgeBox_->setPositionType(brls::PositionType::ABSOLUTE);
    badgeBox_->setPositionTop(6);
    badgeBox_->setPositionRight(6);

    badgeLabel_ = new brls::Label();
    badgeLabel_->setFontSize(11);
    badgeLabel_->setTextColor(nvgRGBA(255, 255, 255, 255));
    badgeBox_->addView(badgeLabel_);
    posterBox->addView(badgeBox_);

    addView(posterBox);

    titleLabel_ = new brls::Label();
    titleLabel_->setFontSize(15);
    titleLabel_->setSingleLine(true);
    titleLabel_->setMarginTop(8);
    titleLabel_->setTextColor(nvgRGBA(pal.textPrimary.r, pal.textPrimary.g, pal.textPrimary.b, 255));
    addView(titleLabel_);

    metaLabel_ = new brls::Label();
    metaLabel_->setFontSize(12);
    metaLabel_->setSingleLine(true);
    metaLabel_->setMarginTop(4);
    metaLabel_->setTextColor(nvgRGBA(pal.textSecondary.r, pal.textSecondary.g, pal.textSecondary.b, 255));
    addView(metaLabel_);

    registerClickAction([this](brls::View*) {
        if (onSelect_) onSelect_(item_);
        return true;
    });

    setDrama(item);
}

void DramaCard::setDrama(const DramaItem& item) {
    item_ = item;
    titleLabel_->setText(item.title);
    std::string meta = item.remarks;
    if (meta.empty() && item.episodeCount > 0) meta = "全" + std::to_string(item.episodeCount) + "集";
    if (!item.heat.empty()) meta += (meta.empty() ? "" : " · ") + item.heat;
    metaLabel_->setText(meta.empty() ? item.displayCategory() : meta);

    std::string badge = item.contentTypeLabel();
    if (!badge.empty()) {
        badgeLabel_->setText(badge);
        badgeBox_->setVisibility(brls::Visibility::VISIBLE);
    } else {
        badgeBox_->setVisibility(brls::Visibility::GONE);
    }

    if (!item.coverUrl.empty()) {
        std::string url = item.coverUrl;
        std::thread([this, url]() {
            std::string local = ImageCacheService::instance().resolveLocalPath(url);
            if (!local.empty()) {
                brls::sync([this, local]() {
                    if (coverImage_) coverImage_->setImageFromFile(local);
                });
            }
        }).detach();
    }
}
#endif

}
