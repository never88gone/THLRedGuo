#pragma once

#include <cstdint>
#include <string>

namespace thl {

struct ThemeColor {
    uint8_t r = 0;
    uint8_t g = 0;
    uint8_t b = 0;
    uint8_t a = 255;
};

struct ThemePalette {
    std::string mode;
    bool isLight = false;
    ThemeColor bgDark;
    ThemeColor bgCard;
    ThemeColor bgCardHover;
    ThemeColor bgElevated;
    ThemeColor bgDialog;
    ThemeColor navBg;
    ThemeColor navBorder;
    ThemeColor textPrimary;
    ThemeColor textSecondary;
    ThemeColor textMuted;
    ThemeColor divider;
    ThemeColor accentRed;
    ThemeColor accentRedLight;
    ThemeColor accentRedDark;
    ThemeColor accentOrange;
    ThemeColor focusRing;
};

class AppTheme {
public:
    static constexpr const char* kDark = "dark";
    static constexpr const char* kLight = "light";
    static constexpr const char* kSystem = "system";
    static constexpr const char* kBrand = "brand";

    static AppTheme& instance();

    void apply(const std::string& mode, bool systemLight = false);
    const ThemePalette& palette() const { return current_; }
    const std::string& mode() const { return mode_; }
    std::string displayName() const;

private:
    AppTheme();
    std::string mode_ = kDark;
    ThemePalette current_;
};

}
