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
    if (!brls::Application::init()) {
        thl::RuntimeLogger::instance().error("Main", "Borealis init failed");
        return EXIT_FAILURE;
    }
    brls::Application::createWindow("糖葫芦Haw");
    brls::Application::setGlobalQuit(true);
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
