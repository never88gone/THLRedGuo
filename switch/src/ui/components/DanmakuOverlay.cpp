#include "ui/components/DanmakuOverlay.hpp"

#include <cstdlib>

namespace thl {

#ifdef THL_HAVE_BOREALIS
namespace {

NVGcolor parseHexColor(const std::string& hex) {
    if (hex.size() >= 7 && hex[0] == '#') {
        unsigned int val = static_cast<unsigned int>(std::strtoul(hex.substr(1, 6).c_str(), nullptr, 16));
        return nvgRGBA((val >> 16) & 0xFF, (val >> 8) & 0xFF, val & 0xFF, 235);
    }
    return nvgRGBA(255, 255, 255, 235);
}

}

DanmakuOverlay::DanmakuOverlay() {
    setFocusable(false);
}

void DanmakuOverlay::updateItems(const std::vector<ActiveDanmaku>& items) {
    items_ = items;
}

void DanmakuOverlay::draw(NVGcontext* vg, float x, float y, float width, float height, brls::Style, brls::FrameContext*) {
    if (items_.empty() || width <= 0 || height <= 0) return;
    nvgSave(vg);
    nvgFontSize(vg, 20.0f);
    nvgTextAlign(vg, NVG_ALIGN_LEFT | NVG_ALIGN_TOP);
    float laneHeight = 32.0f;
    for (const auto& item : items_) {
        float px = x + width * (1.0f - item.progress * 1.35f);
        float py = y + 64.0f + static_cast<float>(item.track) * laneHeight;
        if (py + laneHeight > y + height - 110.0f) continue;
        nvgFillColor(vg, nvgRGBA(0, 0, 0, 185));
        nvgText(vg, px + 1.5f, py + 1.5f, item.text.c_str(), nullptr);
        nvgFillColor(vg, parseHexColor(item.color));
        nvgText(vg, px, py, item.text.c_str(), nullptr);
    }
    nvgRestore(vg);
}
#endif

}
