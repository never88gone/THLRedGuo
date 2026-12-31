cmake_minimum_required(VERSION 3.16)

project(THLRedLookSwitch LANGUAGES C CXX)

set(CMAKE_C_STANDARD 11)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

set(APP_NAME "糖葫芦Haw")
set(APP_AUTHOR "never88gone")
set(APP_VERSION "1.0.0")
set(APP_TITLE_ID "010074484C520000")

option(PLATFORM_SWITCH "Build for Nintendo Switch (devkitA64/libnx)" OFF)
option(PLATFORM_DESKTOP "Build for desktop preview (GLFW/OpenGL)" ON)
option(USE_SYSTEM_CURL "Use system/switch libcurl" ON)
option(USE_SYSTEM_MPV "Use system/switch libmpv" ON)
option(USE_QUICKJS "Link QuickJS runtime" ON)
option(USE_BOREALIS "Link Borealis UI library" ON)
option(USE_MBEDTLS "Use mbedTLS for crypto operations" ON)

if(NINTENDO_SWITCH OR DEFINED ENV{DEVKITPRO})
    if(NINTENDO_SWITCH)
        set(PLATFORM_SWITCH ON CACHE BOOL "" FORCE)
        set(PLATFORM_DESKTOP OFF CACHE BOOL "" FORCE)
    endif()
endif()

set(THL_CORE_SOURCES
    src/app/AppTheme.cpp
    src/core/log/RuntimeLogger.cpp
    src/core/storage/StoragePaths.cpp
    src/core/storage/LocalStore.cpp
    src/core/crypto/AesCrypto.cpp
    src/core/http/HttpClient.cpp
    src/core/js/SourceManager.cpp
    src/core/js/QuickJsRuntime.cpp
    src/core/engine/CoreEngine.cpp
    src/core/player/Mp4Box.cpp
    src/core/player/CencDecryptor.cpp
    src/core/player/DanmakuEngine.cpp
    src/core/player/PlaybackPreloader.cpp
    src/core/player/MpvPlayer.cpp
    src/core/download/HlsDownloader.cpp
    src/core/download/DownloadManager.cpp
    src/core/sync/WebDavPayloadCodec.cpp
    src/core/sync/CloudSyncMerger.cpp
    src/core/sync/WebDavClient.cpp
    src/core/sync/WebDavSyncService.cpp
    src/core/account/AccountService.cpp
    src/core/account/LanPairingService.cpp
    src/core/privacy/PrivacyLockService.cpp
    src/core/image/ImageCacheService.cpp
    src/core/update/AppUpdateService.cpp
)

set(THL_UI_SOURCES
    src/ui/components/DramaCard.cpp
    src/ui/components/DanmakuOverlay.cpp
    src/ui/tabs/HomeTab.cpp
    src/ui/tabs/FeedTab.cpp
    src/ui/tabs/RankingsTab.cpp
    src/ui/tabs/LibraryTab.cpp
    src/ui/tabs/SettingsTab.cpp
    src/ui/activities/MainActivity.cpp
    src/ui/activities/DetailActivity.cpp
    src/ui/activities/PlayerActivity.cpp
    src/ui/activities/SearchActivity.cpp
    src/ui/activities/DownloadsActivity.cpp
    src/ui/activities/AccountActivity.cpp
    src/ui/activities/AnchorActivity.cpp
    src/ui/activities/WebDavActivity.cpp
    src/ui/activities/SourcesActivity.cpp
    src/ui/activities/AboutActivity.cpp
)

add_library(thl_core STATIC ${THL_CORE_SOURCES})

target_include_directories(thl_core PUBLIC
    ${CMAKE_CURRENT_SOURCE_DIR}/include
    ${CMAKE_CURRENT_SOURCE_DIR}/third_party/nlohmann
    ${CMAKE_CURRENT_SOURCE_DIR}/third_party/quickjs
)

target_compile_definitions(thl_core PUBLIC
    THL_APP_NAME="${APP_NAME}"
    THL_APP_VERSION="${APP_VERSION}"
    THL_APP_AUTHOR="${APP_AUTHOR}"
)

if(PLATFORM_SWITCH)
    target_compile_definitions(thl_core PUBLIC __SWITCH__ THL_PLATFORM_SWITCH=1)
else()
    target_compile_definitions(thl_core PUBLIC THL_PLATFORM_DESKTOP=1)
endif()

find_package(Threads REQUIRED)
target_link_libraries(thl_core PUBLIC Threads::Threads)

if(USE_SYSTEM_CURL)
    find_package(CURL REQUIRED)
    target_link_libraries(thl_core PUBLIC CURL::libcurl)
    target_compile_definitions(thl_core PUBLIC THL_HAVE_CURL=1)
endif()

if(USE_MBEDTLS)
    find_path(MBEDTLS_INCLUDE_DIR mbedtls/aes.h)
    find_library(MBEDCRYPTO_LIBRARY NAMES mbedcrypto)
    find_library(MBEDTLS_LIBRARY NAMES mbedtls)
    find_library(MBEDX509_LIBRARY NAMES mbedx509)
    if(MBEDTLS_INCLUDE_DIR AND MBEDCRYPTO_LIBRARY)
        target_include_directories(thl_core PUBLIC ${MBEDTLS_INCLUDE_DIR})
        target_link_libraries(thl_core PUBLIC ${MBEDTLS_LIBRARY} ${MBEDX509_LIBRARY} ${MBEDCRYPTO_LIBRARY})
        target_compile_definitions(thl_core PUBLIC THL_HAVE_MBEDTLS=1)
    endif()
endif()

if(USE_SYSTEM_MPV)
    find_path(MPV_INCLUDE_DIR mpv/client.h)
    find_library(MPV_LIBRARY NAMES mpv)
    if(MPV_INCLUDE_DIR AND MPV_LIBRARY)
        target_include_directories(thl_core PUBLIC ${MPV_INCLUDE_DIR})
        target_link_libraries(thl_core PUBLIC ${MPV_LIBRARY})
        target_compile_definitions(thl_core PUBLIC THL_HAVE_MPV=1)
    endif()
endif()

if(USE_QUICKJS)
    if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/third_party/quickjs/quickjs.c")
        add_library(quickjs STATIC
            third_party/quickjs/quickjs.c
            third_party/quickjs/libregexp.c
            third_party/quickjs/libunicode.c
            third_party/quickjs/cutils.c
        )
        target_include_directories(quickjs PUBLIC third_party/quickjs)
        target_compile_definitions(quickjs PUBLIC CONFIG_VERSION="2024-01-13" _GNU_SOURCE)
        target_link_libraries(thl_core PUBLIC quickjs)
        target_compile_definitions(thl_core PUBLIC THL_HAVE_QUICKJS=1)
    else()
        find_path(QJS_INCLUDE_DIR quickjs.h PATH_SUFFIXES quickjs)
        find_library(QJS_LIBRARY NAMES quickjs)
        if(QJS_INCLUDE_DIR AND QJS_LIBRARY)
            target_include_directories(thl_core PUBLIC ${QJS_INCLUDE_DIR})
            target_link_libraries(thl_core PUBLIC ${QJS_LIBRARY})
            target_compile_definitions(thl_core PUBLIC THL_HAVE_QUICKJS=1)
        endif()
    endif()
endif()

set(THL_APP_TARGET THLRedLookSwitch)

if(USE_BOREALIS AND EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/third_party/borealis/library/CMakeLists.txt")
    set(BRLS_RESOURCES_DIR "${CMAKE_CURRENT_SOURCE_DIR}/romfs" CACHE STRING "" FORCE)
    add_subdirectory(third_party/borealis/library borealis)
    add_executable(${THL_APP_TARGET} src/main.cpp ${THL_UI_SOURCES})
    target_link_libraries(${THL_APP_TARGET} PRIVATE thl_core borealis)
    target_compile_definitions(${THL_APP_TARGET} PRIVATE THL_HAVE_BOREALIS=1)
else()
    add_executable(${THL_APP_TARGET} src/main.cpp ${THL_UI_SOURCES})
    target_link_libraries(${THL_APP_TARGET} PRIVATE thl_core)
endif()

if(PLATFORM_SWITCH)
    if(COMMAND nx_generate_nacp)
        nx_generate_nacp(
            OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/${THL_APP_TARGET}.nacp
            NAME "${APP_NAME}"
            AUTHOR "${APP_AUTHOR}"
            VERSION "${APP_VERSION}"
        )
    endif()
    if(COMMAND nx_create_nro)
        nx_create_nro(${THL_APP_TARGET}
            OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/${THL_APP_TARGET}.nro
            NACP ${CMAKE_CURRENT_BINARY_DIR}/${THL_APP_TARGET}.nacp
            ICON ${CMAKE_CURRENT_SOURCE_DIR}/assets/icon.jpg
            ROMFS ${CMAKE_CURRENT_SOURCE_DIR}/romfs
        )
    endif()
endif()
