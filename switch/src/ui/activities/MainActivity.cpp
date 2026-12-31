#include "ui/activities/MainActivity.hpp"

#include <algorithm>
#include <cstdlib>

#include "app/AppTheme.hpp"
#include "core/engine/CoreEngine.hpp"
#include "ui/activities/DownloadsActivity.hpp"
#include "ui/activities/SearchActivity.hpp"
#include "ui/activities/SourcesActivity.hpp"
#include "ui/activities/WebDavActivity.hpp"
#include "ui/tabs/FeedTab.hpp"
#include "ui/tabs/HomeTab.hpp"
#include "ui/tabs/LibraryTab.hpp"
#include "ui/tabs/RankingsTab.hpp"
#include "ui/tabs/SettingsTab.hpp"

namespace thl {

#ifdef THL_HAVE_BOREALIS
namespace {

struct NavSpec {
    const char* label;
    int tabIndex;
};

const NavSpec kNavSpecs[] = {
    {"发现", 0},
    {"推荐", 1},
    {"榜单", 2},
    {"追剧", 3},
    {"历史", 4},
    {"下载", 5}
};

}

brls::View* MainActivity::createContentView() {
    auto* root = new brls::Box(brls::Axis::COLUMN);
    root->setGrow(1.0f);
    root->setBackgroundColor(nvgRGB(11, 11, 15));

    auto* topBar = new brls::Box(brls::Axis::ROW);
    topBar->setHeight(56);
    topBar->setPadding(0, 18, 0, 16);
    topBar->setBackgroundColor(nvgRGB(14, 15, 20));
    topBar->setAlignItems(brls::AlignItems::CENTER);

    auto* logoBadge = new brls::Box(brls::Axis::ROW);
    logoBadge->setWidth(32);
    logoBadge->setHeight(32);
    logoBadge->setCornerRadius(8);
    logoBadge->setClipsToBounds(true);
    logoBadge->setBackgroundColor(nvgRGB(24, 14, 22));
    auto* logoImg = new brls::Image();
    logoImg->setWidth(32);
    logoImg->setHeight(32);
    logoImg->setScalingType(brls::ImageScalingType::FILL);
    logoImg->setImageFromRes("img/app_icon.png");
    logoBadge->addView(logoImg);
    topBar->addView(logoBadge);

    sourceBtn_ = new brls::Button();
    sourceBtn_->setStyle(&brls::BUTTONSTYLE_DEFAULT);
    std::string srcName = CoreEngine::instance().isReady() ? CoreEngine::instance().activeSourceName() : "糖葫芦Haw · 导入源";
    sourceBtn_->setText(srcName);
    sourceBtn_->setTextColor(nvgRGB(244, 244, 247));
    sourceBtn_->setBackgroundColor(nvgRGB(26, 27, 36));
    sourceBtn_->setCornerRadius(16);
    sourceBtn_->setPadding(5, 14, 5, 14);
    sourceBtn_->setMarginLeft(10);
    sourceBtn_->registerClickAction([](brls::View*) {
        brls::Application::pushActivity(new SourcesActivity());
        return true;
    });
    topBar->addView(sourceBtn_);

    auto* spacer = new brls::Box(brls::Axis::ROW);
    spacer->setGrow(1.0f);
    topBar->addView(spacer);

    auto makeTopBtn = [&](const std::string& text, std::function<void()> onClick) {
        auto* b = new brls::Button();
        b->setStyle(&brls::BUTTONSTYLE_BORDERLESS);
        b->setText(text);
        b->setFontSize(14);
        b->setTextColor(nvgRGB(210, 212, 224));
        b->setPadding(6, 12, 6, 12);
        b->setMarginLeft(6);
        b->setCornerRadius(10);
        b->registerClickAction([onClick](brls::View*) {
            onClick();
            return true;
        });
        topBar->addView(b);
    };

    makeTopBtn("榜单", [this]() { switchTab(2); });
    makeTopBtn("下载", []() { brls::Application::pushActivity(new DownloadsActivity()); });
    makeTopBtn("同步", []() { brls::Application::pushActivity(new WebDavActivity()); });
    makeTopBtn("搜索", []() { brls::Application::pushActivity(new SearchActivity()); });
    makeTopBtn("设置", [this]() { switchTab(6); });

    root->addView(topBar);

    auto* divider = new brls::Box(brls::Axis::ROW);
    divider->setHeight(1);
    divider->setBackgroundColor(nvgRGBA(255, 255, 255, 18));
    root->addView(divider);

    auto* body = new brls::Box(brls::Axis::ROW);
    body->setGrow(1.0f);

    navBox_ = new brls::Box(brls::Axis::COLUMN);
    navBox_->setWidth(92);
    navBox_->setPadding(16, 8, 16, 8);
    navBox_->setBackgroundColor(nvgRGB(14, 15, 20));
    navBox_->setAlignItems(brls::AlignItems::STRETCH);

    navItems_.clear();
    for (const auto& spec : kNavSpecs) {
        auto* item = new brls::Box(brls::Axis::COLUMN);
        item->setHeight(58);
        item->setMarginBottom(6);
        item->setCornerRadius(12);
        item->setFocusable(true);
        item->setAlignItems(brls::AlignItems::CENTER);
        item->setJustifyContent(brls::JustifyContent::CENTER);
        auto* lbl = new brls::Label();
        lbl->setText(spec.label);
        lbl->setFontSize(15);
        lbl->setHorizontalAlign(brls::HorizontalAlign::CENTER);
        item->addView(lbl);
        int idx = spec.tabIndex;
        item->registerClickAction([this, idx](brls::View*) {
            switchTab(idx);
            return true;
        });
        navBox_->addView(item);
        navItems_.push_back(item);
    }

    auto* navSpacer = new brls::Box(brls::Axis::COLUMN);
    navSpacer->setGrow(1.0f);
    navBox_->addView(navSpacer);

    auto* settingsItem = new brls::Box(brls::Axis::COLUMN);
    settingsItem->setHeight(54);
    settingsItem->setCornerRadius(12);
    settingsItem->setFocusable(true);
    settingsItem->setAlignItems(brls::AlignItems::CENTER);
    settingsItem->setJustifyContent(brls::JustifyContent::CENTER);
    auto* setLbl = new brls::Label();
    setLbl->setText("设置");
    setLbl->setFontSize(15);
    setLbl->setHorizontalAlign(brls::HorizontalAlign::CENTER);
    settingsItem->addView(setLbl);
    settingsItem->registerClickAction([this](brls::View*) {
        switchTab(6);
        return true;
    });
    navBox_->addView(settingsItem);
    navItems_.push_back(settingsItem);

    body->addView(navBox_);

    auto* vDivider = new brls::Box(brls::Axis::COLUMN);
    vDivider->setWidth(1);
    vDivider->setBackgroundColor(nvgRGBA(255, 255, 255, 16));
    body->addView(vDivider);

    contentHost_ = new brls::Box(brls::Axis::COLUMN);
    contentHost_->setGrow(1.0f);
    contentHost_->setBackgroundColor(nvgRGB(11, 11, 15));
    body->addView(contentHost_);

    root->addView(body);

    auto* bottomBar = new brls::Box(brls::Axis::ROW);
    bottomBar->setHeight(36);
    bottomBar->setPadding(0, 20, 0, 20);
    bottomBar->setBackgroundColor(nvgRGB(14, 15, 20));
    bottomBar->setAlignItems(brls::AlignItems::CENTER);
    auto* hintLbl = new brls::Label();
    hintLbl->setText("L/R 切栏目  ·  X 搜索  ·  - 切换源  ·  + 退出  ·  A 确定  ·  B 返回");
    hintLbl->setFontSize(12);
    hintLbl->setTextColor(nvgRGB(142, 144, 158));
    bottomBar->addView(hintLbl);
    root->addView(bottomBar);

    root->registerAction("搜索", brls::ControllerButton::BUTTON_X, [](brls::View*) {
        brls::Application::pushActivity(new SearchActivity());
        return true;
    }, true);
    root->registerAction("切换源", brls::ControllerButton::BUTTON_BACK, [](brls::View*) {
        brls::Application::pushActivity(new SourcesActivity());
        return true;
    }, true);
    root->registerAction("上一栏", brls::ControllerButton::BUTTON_LB, [this](brls::View*) {
        switchTab((activeTab_ + 6) % 7);
        return true;
    }, true);
    root->registerAction("下一栏", brls::ControllerButton::BUTTON_RB, [this](brls::View*) {
        switchTab((activeTab_ + 1) % 7);
        return true;
    }, true);
    root->registerAction("退出", brls::ControllerButton::BUTTON_START, [](brls::View*) {
        brls::Application::quit();
        return true;
    }, true);

    const char* initTabEnv = std::getenv("THL_INITIAL_TAB");
    int startTab = initTabEnv ? std::max(0, std::min(6, std::atoi(initTabEnv))) : 0;
    switchTab(startTab);
    return root;
}

void MainActivity::switchTab(int index) {
    activeTab_ = index;
    for (size_t i = 0; i < navItems_.size(); ++i) {
        bool selected = (static_cast<int>(i) == index);
        navItems_[i]->setBackgroundColor(selected ? nvgRGBA(255, 31, 56, 34) : nvgRGBA(0, 0, 0, 0));
        auto children = navItems_[i]->getChildren();
        if (!children.empty()) {
            if (auto* lbl = dynamic_cast<brls::Label*>(children[0])) {
                lbl->setTextColor(selected ? nvgRGB(255, 45, 70) : nvgRGB(190, 192, 206));
            }
        }
    }

    contentHost_->clearViews();
    if (index == 0) {
        contentHost_->addView(new HomeTab());
    } else if (index == 1) {
        contentHost_->addView(new FeedTab());
    } else if (index == 2) {
        contentHost_->addView(new RankingsTab());
    } else if (index == 3) {
        contentHost_->addView(new LibraryTab(0));
    } else if (index == 4) {
        contentHost_->addView(new LibraryTab(1));
    } else if (index == 5) {
        auto* box = new brls::Box(brls::Axis::COLUMN);
        box->setGrow(1.0f);
        box->setPadding(24);
        box->setAlignItems(brls::AlignItems::CENTER);
        box->setJustifyContent(brls::JustifyContent::CENTER);
        auto* lbl = new brls::Label();
        lbl->setText("离线下载队列与已完成视频");
        lbl->setFontSize(18);
        box->addView(lbl);
        auto* btn = new brls::Button();
        btn->setStyle(&brls::BUTTONSTYLE_PRIMARY);
        btn->setText("打开下载管理");
        btn->setTextColor(nvgRGB(255, 255, 255));
        btn->setMarginTop(16);
        btn->registerClickAction([](brls::View*) {
            brls::Application::pushActivity(new DownloadsActivity());
            return true;
        });
        box->addView(btn);
        contentHost_->addView(box);
    } else {
        contentHost_->addView(new SettingsTab());
    }
}
#endif

}
