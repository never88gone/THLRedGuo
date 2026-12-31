#include "ui/components/DramaCard.hpp"

#include <thread>

#include "app/AppTheme.hpp"
#include "core/image/ImageCacheService.hpp"

namespace thl {

#ifdef THL_HAVE_BOREALIS
namespace {

NVGcolor fallbackPosterColor(const std::string& seed) {
    unsigned int h = 2166136261u;
    for (unsigned char c : seed) {
        h ^= c;
        h *= 16777619u;
    }
    static const NVGcolor kPalette[] = {
        nvgRGB(48, 30, 44),
        nvgRGB(30, 38, 56),
        nvgRGB(54, 38, 28),
        nvgRGB(28, 48, 46),
        nvgRGB(44, 34, 60),
        nvgRGB(58, 30, 36)
    };
    return kPalette[h % 6];
}

}

DramaCard::DramaCard(const DramaItem& item, std::function<void(const DramaItem&)> onSelect)
    : brls::Box(brls::Axis::COLUMN), item_(item), onSelect_(std::move(onSelect)) {
    setWidth(182);
    setHeight(304);
    setPadding(0);
    setCornerRadius(12);
    setFocusable(true);
    setHighlightCornerRadius(14);
    setAlignItems(brls::AlignItems::STRETCH);

    posterBox_ = new brls::Box(brls::Axis::COLUMN);
    posterBox_->setWidth(182);
    posterBox_->setHeight(242);
    posterBox_->setCornerRadius(12);
    posterBox_->setClipsToBounds(true);
    posterBox_->setBackgroundColor(fallbackPosterColor(item.id.empty() ? item.title : item.id));

    auto* posterOverlay = new brls::Box(brls::Axis::COLUMN);
    posterOverlay->setPositionType(brls::PositionType::ABSOLUTE);
    posterOverlay->setPositionTop(0);
    posterOverlay->setPositionBottom(0);
    posterOverlay->setPositionLeft(0);
    posterOverlay->setPositionRight(0);
    posterOverlay->setPadding(12);
    posterOverlay->setJustifyContent(brls::JustifyContent::CENTER);
    posterOverlay->setAlignItems(brls::AlignItems::CENTER);

    posterFallbackTitle_ = new brls::Label();
    posterFallbackTitle_->setText(item.title);
    posterFallbackTitle_->setFontSize(14);
    posterFallbackTitle_->setHorizontalAlign(brls::HorizontalAlign::CENTER);
    posterFallbackTitle_->setTextColor(nvgRGBA(255, 255, 255, 210));
    posterOverlay->addView(posterFallbackTitle_);
    posterBox_->addView(posterOverlay);

    coverImage_ = new brls::Image();
    coverImage_->setWidth(182);
    coverImage_->setHeight(242);
    coverImage_->setScalingType(brls::ImageScalingType::FILL);
    coverImage_->setVisibility(brls::Visibility::GONE);
    posterBox_->addView(coverImage_);

    typeBadgeBox_ = new brls::Box(brls::Axis::ROW);
    typeBadgeBox_->setBackgroundColor(nvgRGBA(255, 31, 56, 230));
    typeBadgeBox_->setCornerRadius(6);
    typeBadgeBox_->setPadding(2, 6, 2, 6);
    typeBadgeBox_->setPositionType(brls::PositionType::ABSOLUTE);
    typeBadgeBox_->setPositionTop(8);
    typeBadgeBox_->setPositionRight(8);

    typeBadgeLabel_ = new brls::Label();
    typeBadgeLabel_->setFontSize(11);
    typeBadgeLabel_->setTextColor(nvgRGBA(255, 255, 255, 255));
    typeBadgeBox_->addView(typeBadgeLabel_);
    posterBox_->addView(typeBadgeBox_);

    epBadgeBox_ = new brls::Box(brls::Axis::ROW);
    epBadgeBox_->setBackgroundColor(nvgRGBA(0, 0, 0, 175));
    epBadgeBox_->setCornerRadius(6);
    epBadgeBox_->setPadding(2, 7, 2, 7);
    epBadgeBox_->setPositionType(brls::PositionType::ABSOLUTE);
    epBadgeBox_->setPositionBottom(8);
    epBadgeBox_->setPositionLeft(8);

    epBadgeLabel_ = new brls::Label();
    epBadgeLabel_->setFontSize(11);
    epBadgeLabel_->setTextColor(nvgRGBA(255, 255, 255, 240));
    epBadgeBox_->addView(epBadgeLabel_);
    posterBox_->addView(epBadgeBox_);

    addView(posterBox_);

    titleLabel_ = new brls::Label();
    titleLabel_->setFontSize(14);
    titleLabel_->setSingleLine(true);
    titleLabel_->setMarginTop(8);
    titleLabel_->setTextColor(nvgRGBA(244, 244, 247, 255));
    addView(titleLabel_);

    metaLabel_ = new brls::Label();
    metaLabel_->setFontSize(12);
    metaLabel_->setSingleLine(true);
    metaLabel_->setMarginTop(3);
    metaLabel_->setTextColor(nvgRGBA(142, 144, 158, 255));
    addView(metaLabel_);

    registerClickAction([this](brls::View*) {
        if (onSelect_) onSelect_(item_);
        return true;
    });

    setDrama(item);
}

DramaCard::~DramaCard() {
    alive_->store(false);
    imgGen_->fetch_add(1);
}

void DramaCard::setDrama(const DramaItem& item) {
    int myGen = imgGen_->fetch_add(1) + 1;
    item_ = item;
    posterBox_->setBackgroundColor(fallbackPosterColor(item.id.empty() ? item.title : item.id));
    if (posterFallbackTitle_) {
        posterFallbackTitle_->setText(item.title);
        posterFallbackTitle_->setVisibility(brls::Visibility::VISIBLE);
    }
    coverImage_->setVisibility(brls::Visibility::GONE);
    titleLabel_->setText(item.title);

    std::string epText = item.remarks;
    if (epText.empty() && item.episodeCount > 0) {
        epText = "共 " + std::to_string(item.episodeCount) + " 集";
    }
    if (!epText.empty()) {
        epBadgeLabel_->setText(epText);
        epBadgeBox_->setVisibility(brls::Visibility::VISIBLE);
    } else {
        epBadgeBox_->setVisibility(brls::Visibility::GONE);
    }

    std::string meta = item.displayCategory();
    if (!item.heat.empty()) {
        meta += " · " + item.heat;
    }
    metaLabel_->setText(meta);

    std::string badge = item.contentTypeLabel();
    if (!badge.empty()) {
        typeBadgeLabel_->setText(badge);
        typeBadgeBox_->setVisibility(brls::Visibility::VISIBLE);
    } else {
        typeBadgeBox_->setVisibility(brls::Visibility::GONE);
    }

    if (!item.coverUrl.empty()) {
        std::string url = item.coverUrl;
        if (url.rfind("http://", 0) != 0 && url.rfind("https://", 0) != 0) {
            coverImage_->setImageFromFile(url);
            coverImage_->setVisibility(brls::Visibility::VISIBLE);
            if (posterFallbackTitle_) posterFallbackTitle_->setVisibility(brls::Visibility::GONE);
        } else {
            auto alive = alive_;
            auto imgGen = imgGen_;
            std::thread([this, alive, imgGen, myGen, url]() {
                if (!alive->load() || imgGen->load() != myGen) return;
                std::string local = ImageCacheService::instance().resolveLocalPath(url);
                if (local.empty() || !alive->load() || imgGen->load() != myGen) return;
                DecodedImage webp = ImageCacheService::instance().resolveDecodedRgba(url);
                brls::sync([this, alive, imgGen, myGen, local, webp]() {
                    if (!alive->load() || imgGen->load() != myGen || !coverImage_) return;
                    if (webp.valid()) {
                        NVGcontext* vg = brls::Application::getNVGContext();
                        if (vg) {
                            int tex = nvgCreateImageRGBA(vg, webp.width, webp.height, 0, webp.rgba.data());
                            if (tex > 0) {
                                coverImage_->innerSetImage(tex);
                                coverImage_->setVisibility(brls::Visibility::VISIBLE);
                                if (posterFallbackTitle_) posterFallbackTitle_->setVisibility(brls::Visibility::GONE);
                                return;
                            }
                        }
                    }
                    coverImage_->setImageFromFile(local);
                    coverImage_->setVisibility(brls::Visibility::VISIBLE);
                    if (posterFallbackTitle_) posterFallbackTitle_->setVisibility(brls::Visibility::GONE);
                });
            }).detach();
        }
    }
}
#endif

}
