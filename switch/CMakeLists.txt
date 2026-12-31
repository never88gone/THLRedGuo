cmake_minimum_required(VERSION 3.16)

project(THLRedLookSwitch LANGUAGES C CXX)

set(CMAKE_C_STANDARD 11)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

set(APP_NAME "糖葫芦Haw")
set(APP_AUTHOR "never88gone")
set(APP_VERSION "1.0.0")
set(APP_BUILD_NUMBER "0" CACHE STRING "Beijing build number (YYDDDHHmm)")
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
    src/ui/components/VideoSurface.cpp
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
)

target_compile_definitions(thl_core PUBLIC
    THL_APP_NAME="${APP_NAME}"
    THL_APP_VERSION="${APP_VERSION}"
    THL_APP_BUILD_NUMBER="${APP_BUILD_NUMBER}"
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
    find_path(MBEDTLS_INCLUDE_DIR mbedtls/aes.h
        HINTS /opt/homebrew/opt/mbedtls@3/include /usr/local/opt/mbedtls@3/include)
    find_library(MBEDCRYPTO_LIBRARY NAMES mbedcrypto
        HINTS /opt/homebrew/opt/mbedtls@3/lib /usr/local/opt/mbedtls@3/lib)
    find_library(MBEDTLS_LIBRARY NAMES mbedtls
        HINTS /opt/homebrew/opt/mbedtls@3/lib /usr/local/opt/mbedtls@3/lib)
    find_library(MBEDX509_LIBRARY NAMES mbedx509
        HINTS /opt/homebrew/opt/mbedtls@3/lib /usr/local/opt/mbedtls@3/lib)
    if(MBEDTLS_INCLUDE_DIR AND MBEDCRYPTO_LIBRARY)
        target_include_directories(thl_core PUBLIC ${MBEDTLS_INCLUDE_DIR})
        target_link_libraries(thl_core PUBLIC ${MBEDTLS_LIBRARY} ${MBEDX509_LIBRARY} ${MBEDCRYPTO_LIBRARY})
        target_compile_definitions(thl_core PUBLIC THL_HAVE_MBEDTLS=1)
    endif()
endif()

if(USE_SYSTEM_MPV)
    if(PLATFORM_SWITCH)
        find_package(PkgConfig REQUIRED)
        pkg_check_modules(MPV REQUIRED mpv)
        target_include_directories(thl_core PUBLIC ${MPV_INCLUDE_DIRS})
        target_link_libraries(thl_core PUBLIC ${MPV_STATIC_LDFLAGS})
        target_compile_definitions(thl_core PUBLIC THL_HAVE_MPV=1)
    else()
        find_path(MPV_INCLUDE_DIR mpv/client.h
            HINTS /opt/homebrew/opt/mpv/include /opt/homebrew/include /usr/local/include)
        find_library(MPV_LIBRARY NAMES mpv
            HINTS /opt/homebrew/opt/mpv/lib /opt/homebrew/lib /usr/local/lib)
        if(MPV_INCLUDE_DIR AND MPV_LIBRARY)
            target_include_directories(thl_core PUBLIC ${MPV_INCLUDE_DIR})
            target_link_libraries(thl_core PUBLIC ${MPV_LIBRARY})
            target_compile_definitions(thl_core PUBLIC THL_HAVE_MPV=1)
        endif()
    endif()
endif()

find_path(WEBP_INCLUDE_DIR webp/decode.h
    HINTS /opt/homebrew/opt/webp/include /usr/local/include)
find_library(WEBP_LIBRARY NAMES webp
    HINTS /opt/homebrew/opt/webp/lib /usr/local/lib)
if(PLATFORM_SWITCH AND DEFINED ENV{DEVKITPRO})
    find_path(WEBP_INCLUDE_DIR webp/decode.h PATHS "$ENV{DEVKITPRO}/portlibs/switch/include" NO_DEFAULT_PATH)
    find_library(WEBP_LIBRARY NAMES webp PATHS "$ENV{DEVKITPRO}/portlibs/switch/lib" NO_DEFAULT_PATH)
endif()
if(WEBP_INCLUDE_DIR AND WEBP_LIBRARY)
    target_include_directories(thl_core PUBLIC ${WEBP_INCLUDE_DIR})
    target_link_libraries(thl_core PUBLIC ${WEBP_LIBRARY})
    target_compile_definitions(thl_core PUBLIC THL_HAVE_WEBP=1)
endif()

if(USE_QUICKJS)
    if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/third_party/quickjs/quickjs.c")
        if(PLATFORM_SWITCH AND EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/cmake/patch_quickjs_switch.py")
            execute_process(COMMAND python3 "${CMAKE_CURRENT_SOURCE_DIR}/cmake/patch_quickjs_switch.py" "${CMAKE_CURRENT_SOURCE_DIR}/third_party/quickjs/quickjs.c")
        endif()
        set(QJS_SOURCES
            third_party/quickjs/quickjs.c
            third_party/quickjs/libregexp.c
            third_party/quickjs/libunicode.c
            third_party/quickjs/cutils.c
        )
        if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/third_party/quickjs/dtoa.c")
            list(APPEND QJS_SOURCES third_party/quickjs/dtoa.c)
        endif()
        add_library(quickjs STATIC ${QJS_SOURCES})
        target_include_directories(quickjs PRIVATE third_party/quickjs)
        set(QJS_PUBLIC_INC "${CMAKE_CURRENT_BINARY_DIR}/qjs_include")
        file(MAKE_DIRECTORY "${QJS_PUBLIC_INC}")
        file(COPY "${CMAKE_CURRENT_SOURCE_DIR}/third_party/quickjs/quickjs.h" DESTINATION "${QJS_PUBLIC_INC}")
        target_include_directories(quickjs PUBLIC "${QJS_PUBLIC_INC}")
        target_compile_definitions(quickjs PUBLIC CONFIG_VERSION="2026-06-04" _GNU_SOURCE)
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
    target_include_directories(thl_core PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/third_party/borealis/library/include/borealis/extern")
    target_compile_definitions(thl_core PRIVATE THL_HAVE_GL_RENDER=1)
    set(THL_RESOURCES_ROOT "${CMAKE_CURRENT_BINARY_DIR}")
    set(THL_RESOURCES_OUT "${THL_RESOURCES_ROOT}/resources")
    file(COPY "${CMAKE_CURRENT_SOURCE_DIR}/third_party/borealis/resources/" DESTINATION "${THL_RESOURCES_OUT}")
    file(COPY "${CMAKE_CURRENT_SOURCE_DIR}/romfs/js" DESTINATION "${THL_RESOURCES_OUT}")
    if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/romfs/img")
        file(COPY "${CMAKE_CURRENT_SOURCE_DIR}/romfs/img/" DESTINATION "${THL_RESOURCES_OUT}/img")
    endif()
    if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/romfs/i18n")
        file(COPY "${CMAKE_CURRENT_SOURCE_DIR}/romfs/i18n/" DESTINATION "${THL_RESOURCES_OUT}/i18n")
    endif()
    set(BRLS_RESOURCES_DIR "${THL_RESOURCES_ROOT}" CACHE STRING "" FORCE)
    set(BRLS_UNITY_BUILD OFF CACHE BOOL "" FORCE)
    if(PLATFORM_SWITCH)
        set(PLATFORM_DESKTOP OFF CACHE BOOL "" FORCE)
        set(USE_SYSTEM_GLFW ON CACHE BOOL "" FORCE)
    else()
        set(USE_SYSTEM_GLFW OFF CACHE BOOL "" FORCE)
    endif()
    add_subdirectory(third_party/borealis/library borealis)
    if(PLATFORM_SWITCH AND DEFINED ENV{DEVKITPRO})
        target_include_directories(borealis BEFORE PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/third_party/borealis/library/include/borealis/extern/tinyxml2")
        target_include_directories(borealis SYSTEM PRIVATE "$ENV{DEVKITPRO}/portlibs/switch/include")
    endif()
    add_executable(${THL_APP_TARGET} src/main.cpp ${THL_UI_SOURCES})
    target_link_libraries(${THL_APP_TARGET} PRIVATE thl_core borealis)
    if(APPLE AND PLATFORM_DESKTOP)
        target_link_libraries(${THL_APP_TARGET} PRIVATE "-framework CoreWLAN")
    endif()
    target_compile_definitions(${THL_APP_TARGET} PRIVATE THL_HAVE_BOREALIS=1)
else()
    add_executable(${THL_APP_TARGET} src/main.cpp ${THL_UI_SOURCES})
    target_link_libraries(${THL_APP_TARGET} PRIVATE thl_core)
endif()

if(PLATFORM_SWITCH)
    if(COMMAND nx_generate_nacp)
        set(THL_NACP_VERSION "${APP_VERSION}")
        if(NOT APP_BUILD_NUMBER STREQUAL "" AND NOT APP_BUILD_NUMBER STREQUAL "0")
            set(THL_NACP_VERSION "${APP_VERSION}+${APP_BUILD_NUMBER}")
        endif()
        nx_generate_nacp(
            OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/${THL_APP_TARGET}.nacp
            NAME "${APP_NAME}"
            AUTHOR "${APP_AUTHOR}"
            VERSION "${THL_NACP_VERSION}"
        )
    endif()
    if(COMMAND nx_create_nro)
        set(THL_NRO_ROMFS "${CMAKE_CURRENT_SOURCE_DIR}/romfs")
        if(DEFINED THL_RESOURCES_OUT)
            set(THL_NRO_ROMFS "${THL_RESOURCES_OUT}")
        endif()
        nx_create_nro(${THL_APP_TARGET}
            OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/${THL_APP_TARGET}.nro
            NACP ${CMAKE_CURRENT_BINARY_DIR}/${THL_APP_TARGET}.nacp
            ICON ${CMAKE_CURRENT_SOURCE_DIR}/assets/icon.jpg
            ROMFS ${THL_NRO_ROMFS}
        )
    endif()
endif()
