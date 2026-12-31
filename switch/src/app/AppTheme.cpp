#include "app/AppTheme.hpp"

namespace thl {

AppTheme& AppTheme::instance() {
    static AppTheme inst;
    return inst;
}

AppTheme::AppTheme() {
    apply(kDark, false);
}

void AppTheme::apply(const std::string& mode, bool systemLight) {
    mode_ = mode.empty() ? kDark : mode;
    bool useLight = (mode_ == kLight) || (mode_ == kSystem && systemLight);
    if (useLight) {
        current_ = {
            mode_, true,
            {244, 245, 247, 255},
            {255, 255, 255, 255},
            {234, 236, 239, 255},
            {255, 255, 255, 255},
            {255, 255, 255, 255},
            {255, 255, 255, 245},
            {0, 0, 0, 22},
            {24, 24, 27, 255},
            {82, 82, 91, 255},
            {156, 163, 175, 255},
            {0, 0, 0, 26},
            {232, 14, 33, 255},
            {255, 54, 71, 255},
            {196, 8, 24, 255},
            {196, 12, 30, 255},
            {232, 14, 33, 255}
        };
        return;
    }
    if (mode_ == kBrand) {
        current_ = {
            mode_, false,
            {26, 9, 13, 255},
            {41, 16, 22, 255},
            {56, 22, 30, 255},
            {48, 19, 26, 255},
            {41, 16, 22, 255},
            {21, 7, 10, 245},
            {255, 110, 128, 56},
            {255, 245, 246, 255},
            {217, 167, 176, 255},
            {255, 216, 223, 136},
            {255, 120, 140, 41},
            {255, 31, 56, 255},
            {255, 77, 100, 255},
            {217, 9, 34, 255},
            {255, 82, 50, 255},
            {255, 77, 100, 255}
        };
        return;
    }
    current_ = {
        mode_, false,
        {22, 22, 25, 255},
        {28, 28, 33, 255},
        {36, 36, 42, 255},
        {36, 36, 42, 255},
        {28, 28, 33, 255},
        {20, 20, 24, 242},
        {255, 255, 255, 26},
        {244, 244, 247, 255},
        {170, 170, 182, 255},
        {128, 128, 142, 255},
        {255, 255, 255, 20},
        {255, 31, 56, 255},
        {255, 77, 100, 255},
        {204, 14, 34, 255},
        {255, 102, 51, 255},
        {255, 68, 88, 255}
    };
}

std::string AppTheme::displayName() const {
    if (mode_ == kLight) return "浅色模式";
    if (mode_ == kSystem) return "跟随系统";
    if (mode_ == kBrand) return "红果品牌红";
    return "深色模式";
}

}
