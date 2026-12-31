#include <cstdlib>
#include <iostream>

#include "app/AppTheme.hpp"
#include "core/account/AccountService.hpp"
#include "core/download/DownloadManager.hpp"
#include "core/engine/CoreEngine.hpp"
#include "core/http/HttpClient.hpp"
#include "core/log/RuntimeLogger.hpp"
#include "core/player/MpvPlayer.hpp"
#include "core/storage/LocalStore.hpp"
#include "core/storage/StoragePaths.hpp"
#include "ui/activities/MainActivity.hpp"

#ifdef THL_HAVE_BOREALIS
#include <borealis.hpp>
#endif

#ifdef __SWITCH__
#include <switch.h>
#endif

int main(int, char**) {
#ifdef __SWITCH__
    romfsInit();
    socketInitializeDefault();
#endif

    thl::StoragePaths::instance().initialize();
    thl::HttpClient::instance().globalInit();
    thl::LocalStore::instance().load();
    thl::AppTheme::instance().apply(thl::LocalStore::instance().preferences().themeMode);
    thl::AccountService::instance().load();
    thl::DownloadManager::instance().load();
    thl::MpvPlayer::instance().initialize();
    thl::CoreEngine::instance().initialize();

#ifdef THL_HAVE_BOREALIS
    brls::Logger::setLogLevel(brls::LogLevel::LOG_INFO);
    brls::Platform::APP_LOCALE_DEFAULT = brls::LOCALE_ZH_HANS;
    if (!brls::Application::init()) {
        thl::RuntimeLogger::instance().error("Main", "Borealis init failed");
        return EXIT_FAILURE;
    }

    auto& dark = brls::Theme::getDarkTheme();
    dark.addColor("brls/clear", nvgRGB(22, 22, 25));
    dark.addColor("brls/background", nvgRGB(22, 22, 25));
    dark.addColor("brls/sidebar/background", nvgRGB(28, 28, 33));
    dark.addColor("brls/sidebar/active_item", nvgRGB(255, 31, 56));
    dark.addColor("brls/sidebar/separator", nvgRGBA(255, 255, 255, 24));
    dark.addColor("brls/applet_frame/separator", nvgRGBA(255, 255, 255, 26));
    dark.addColor("brls/accent", nvgRGB(255, 31, 56));
    dark.addColor("brls/highlight/color1", nvgRGB(255, 31, 56));
    dark.addColor("brls/highlight/color2", nvgRGB(255, 92, 68));
    dark.addColor("brls/click_pulse", nvgRGBA(255, 31, 56, 48));
    dark.addColor("brls/button/primary_enabled_background", nvgRGB(255, 31, 56));
    dark.addColor("brls/button/primary_enabled_text", nvgRGB(255, 255, 255));
    dark.addColor("brls/button/primary_disabled_text", nvgRGBA(255, 255, 255, 180));
    dark.addColor("brls/button/highlight_enabled_text", nvgRGB(255, 77, 100));
    dark.addColor("brls/button/default_enabled_background", nvgRGB(42, 42, 50));
    dark.addColor("brls/button/default_enabled_text", nvgRGB(244, 244, 247));
    dark.addColor("brls/list/listItem_value_color", nvgRGB(255, 92, 112));

    auto style = brls::getStyle();
    style.addMetric("brls/button/padding_top_bottom", 8.0f);
    style.addMetric("brls/button/padding_sides", 20.0f);
    style.addMetric("brls/button/corner_radius", 10.0f);

    brls::Application::createWindow("糖葫芦Haw");

#if defined(__APPLE__) && !defined(__SWITCH__)
    NVGcontext* vg = brls::Application::getNVGContext();
    const char* cjkCandidates[] = {
        "/System/Library/Fonts/STHeiti Medium.ttc",
        "/System/Library/Fonts/Hiragino Sans GB.ttc",
        "/System/Library/Fonts/STHeiti Light.ttc"
    };
    for (const char* fontPath : cjkCandidates) {
        if (thl::StoragePaths::fileExists(fontPath) &&
            brls::Application::loadFontFromFile(brls::FONT_CHINESE_SIMPLIFIED, fontPath)) {
            int regId = brls::Application::getFont(brls::FONT_REGULAR);
            int cjkId = brls::Application::getFont(brls::FONT_CHINESE_SIMPLIFIED);
            if (vg && regId != brls::FONT_INVALID && cjkId != brls::FONT_INVALID) {
                nvgAddFallbackFontId(vg, regId, cjkId);
            }
            break;
        }
    }
#endif

    brls::Application::getPlatform()->setThemeVariant(
        thl::AppTheme::instance().palette().isLight ? brls::ThemeVariant::LIGHT : brls::ThemeVariant::DARK);
    brls::Application::setGlobalQuit(false);
    brls::Application::pushActivity(new thl::MainActivity());
    while (brls::Application::mainLoop()) {
        thl::MpvPlayer::instance().pollEvents();
    }
#else
    std::cout << "THLRedLookSwitch core initialized (" << THL_APP_VERSION << ")" << std::endl;
#endif

    thl::MpvPlayer::instance().destroy();
    thl::HttpClient::instance().globalCleanup();

#ifdef __SWITCH__
    socketExit();
    romfsExit();
#endif
    return EXIT_SUCCESS;
}
