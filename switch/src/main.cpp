#include <cstdlib>
#include <iostream>
#include <string>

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
#include "ui/activities/PlayerActivity.hpp"

#ifdef THL_HAVE_BOREALIS
#include <borealis.hpp>
#endif

#ifdef __SWITCH__
#include <switch.h>
#endif

int main(int argc, char** argv) {
#ifdef __SWITCH__
    romfsInit();
    socketInitializeDefault();
#endif

    std::string verifyVideoPath;
    for (int i = 1; i + 1 < argc; ++i) {
        if (std::string(argv[i]) == "--verify-video") {
            verifyVideoPath = argv[i + 1];
        }
    }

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
    dark.addColor("brls/clear", nvgRGB(11, 11, 15));
    dark.addColor("brls/background", nvgRGB(11, 11, 15));
    dark.addColor("brls/sidebar/background", nvgRGB(14, 15, 20));
    dark.addColor("brls/sidebar/active_item", nvgRGB(255, 31, 56));
    dark.addColor("brls/sidebar/separator", nvgRGBA(255, 255, 255, 20));
    dark.addColor("brls/applet_frame/separator", nvgRGBA(255, 255, 255, 22));
    dark.addColor("brls/accent", nvgRGB(255, 31, 56));
    dark.addColor("brls/highlight/color1", nvgRGB(255, 31, 56));
    dark.addColor("brls/highlight/color2", nvgRGB(255, 92, 68));
    dark.addColor("brls/click_pulse", nvgRGBA(255, 31, 56, 48));
    dark.addColor("brls/button/primary_enabled_background", nvgRGB(255, 31, 56));
    dark.addColor("brls/button/primary_enabled_text", nvgRGB(255, 255, 255));
    dark.addColor("brls/button/primary_disabled_text", nvgRGBA(255, 255, 255, 180));
    dark.addColor("brls/button/highlight_enabled_text", nvgRGB(255, 77, 100));
    dark.addColor("brls/button/default_enabled_background", nvgRGB(32, 33, 44));
    dark.addColor("brls/button/default_enabled_text", nvgRGB(244, 244, 247));
    dark.addColor("brls/list/listItem_value_color", nvgRGB(255, 92, 112));

    auto style = brls::getStyle();
    style.addMetric("brls/button/padding_top_bottom", 8.0f);
    style.addMetric("brls/button/padding_sides", 18.0f);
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

    if (!verifyVideoPath.empty()) {
        thl::DramaDetail demo;
        demo.id = "verify_local";
        demo.title = "视频播放与 CENC 解密验证";
        demo.episodeCount = 53;
        for (int i = 1; i <= 53; ++i) {
            demo.episodes.push_back({i, "第" + std::to_string(i) + "集", verifyVideoPath, "ep_" + std::to_string(i), "default", true, i == 2});
        }
        demo.seasons = {
            {"s1", "s1", "第1季", 1, "", 53, "", true, false},
            {"s2", "s2", "第2季", 2, "", 53, "", true, true},
            {"s3", "s3", "第3季", 3, "", 48, "", true, false}
        };
        brls::Application::pushActivity(new thl::PlayerActivity(demo, 2, verifyVideoPath));
    } else {
        brls::Application::pushActivity(new thl::MainActivity());
    }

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
