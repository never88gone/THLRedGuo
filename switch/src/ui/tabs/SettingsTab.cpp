#include "ui/tabs/SettingsTab.hpp"

#include "app/AppTheme.hpp"
#include "core/engine/CoreEngine.hpp"
#include "core/image/ImageCacheService.hpp"
#include "core/privacy/PrivacyLockService.hpp"
#include "core/storage/LocalStore.hpp"
#include "ui/activities/AboutActivity.hpp"
#include "ui/activities/AccountActivity.hpp"
#include "ui/activities/DownloadsActivity.hpp"
#include "ui/activities/SourcesActivity.hpp"
#include "ui/activities/WebDavActivity.hpp"

namespace thl {

#ifdef THL_HAVE_BOREALIS
SettingsTab::SettingsTab() : brls::Box(brls::Axis::COLUMN) {
    setGrow(1.0f);
    auto* scroll = new brls::ScrollingFrame();
    scroll->setGrow(1.0f);
    auto* list = new brls::Box(brls::Axis::COLUMN);
    list->setPadding(20);

    auto addCell = [&](const std::string& title, const std::string& detail, std::function<void()> onClick) {
        auto* cell = new brls::DetailCell();
        cell->setText(title);
        cell->setDetailText(detail);
        cell->setMarginBottom(8);
        cell->registerClickAction([onClick](brls::View*) {
            onClick();
            return true;
        });
        list->addView(cell);
    };

    addCell("数据源管理", CoreEngine::instance().activeSourceName(), []() {
        brls::Application::pushActivity(new SourcesActivity());
    });
    addCell("外观主题", AppTheme::instance().displayName(), []() {
        auto prefs = LocalStore::instance().preferences();
        if (prefs.themeMode == AppTheme::kDark) prefs.themeMode = AppTheme::kBrand;
        else if (prefs.themeMode == AppTheme::kBrand) prefs.themeMode = AppTheme::kLight;
        else prefs.themeMode = AppTheme::kDark;
        LocalStore::instance().setPreferences(prefs);
        AppTheme::instance().apply(prefs.themeMode);
        brls::Application::notify("已切换主题：" + AppTheme::instance().displayName());
    });
    addCell("离线下载管理", "队列 / 范围下载 / 缓存", []() {
        brls::Application::pushActivity(new DownloadsActivity());
    });
    addCell("WebDAV 云同步", "跨端加密合并（AES-256-GCM）", []() {
        brls::Application::pushActivity(new WebDavActivity());
    });
    addCell("账号与局域网配对", "同步云端收藏与历史", []() {
        brls::Application::pushActivity(new AccountActivity());
    });
    addCell("隐私锁", PrivacyLockService::instance().isEnabled() ? "已开启" : "未开启", []() {
        if (PrivacyLockService::instance().isEnabled()) {
            brls::Application::getPlatform()->getImeManager()->openForText(
                [](std::string pin) {
                    if (pin.empty()) return;
                    if (PrivacyLockService::instance().verifyPin(pin)) {
                        PrivacyLockService::instance().disable();
                        brls::Application::notify("验证通过，隐私锁已关闭");
                    } else {
                        brls::Application::notify("PIN 错误，无法关闭隐私锁");
                    }
                },
                "验证隐私锁 PIN", "请输入当前 PIN 以关闭隐私锁", 8, "");
        } else {
            brls::Application::getPlatform()->getImeManager()->openForText(
                [](std::string pin) {
                    if (pin.size() >= 4) {
                        PrivacyLockService::instance().setPin(pin);
                        brls::Application::notify("隐私锁 PIN 已设置");
                    } else if (!pin.empty()) {
                        brls::Application::notify("PIN 至少需要 4 位");
                    }
                },
                "设置隐私锁 PIN", "请输入 4~8 位数字", 8, "");
        }
    });
    addCell("清理图片缓存",
            std::to_string(ImageCacheService::instance().cacheSizeBytes() / (1024 * 1024)) + " MB",
            []() {
                ImageCacheService::instance().clearCache();
                brls::Application::notify("已清理海报缓存");
            });
    std::string verDetail = "版本 " THL_APP_VERSION;
#ifdef THL_APP_BUILD_NUMBER
    std::string buildStr = THL_APP_BUILD_NUMBER;
    if (!buildStr.empty() && buildStr != "0") {
        verDetail += " (Build " + buildStr + ")";
    }
#endif
    addCell("关于与检查更新", verDetail, []() {
        brls::Application::pushActivity(new AboutActivity());
    });

    scroll->setContentView(list);
    addView(scroll);
}
#endif

}
