#include "ui/activities/MainActivity.hpp"

#include "ui/activities/SearchActivity.hpp"
#include "ui/activities/SourcesActivity.hpp"
#include "ui/tabs/FeedTab.hpp"
#include "ui/tabs/HomeTab.hpp"
#include "ui/tabs/LibraryTab.hpp"
#include "ui/tabs/RankingsTab.hpp"
#include "ui/tabs/SettingsTab.hpp"

namespace thl {

#ifdef THL_HAVE_BOREALIS
brls::View* MainActivity::createContentView() {
    auto* tabFrame = new brls::TabFrame();
    tabFrame->setTitle("糖葫芦Haw");

    tabFrame->addTab("首页", []() { return new HomeTab(); });
    tabFrame->addTab("推荐", []() { return new FeedTab(); });
    tabFrame->addTab("榜单", []() { return new RankingsTab(); });
    tabFrame->addTab("片库", []() { return new LibraryTab(); });
    tabFrame->addTab("设置", []() { return new SettingsTab(); });

    tabFrame->registerAction("搜索", brls::ControllerButton::BUTTON_X, [](brls::View*) {
        brls::Application::pushActivity(new SearchActivity());
        return true;
    });
    tabFrame->registerAction("切换源", brls::ControllerButton::BUTTON_BACK, [](brls::View*) {
        brls::Application::pushActivity(new SourcesActivity());
        return true;
    });
    return tabFrame;
}
#endif

}
