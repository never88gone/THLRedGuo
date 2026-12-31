#include "include/media_kit_libs_windows_video/media_kit_libs_windows_video_plugin_c_api.h"

#include <windows.h>

#include <iostream>
#include <mutex>
#include <string>

#include <flutter/plugin_registrar_windows.h>

#pragma comment(linker, "/export:mpv_abort_async_command=libmpv-2.mpv_abort_async_command")
#pragma comment(linker, "/export:mpv_client_api_version=libmpv-2.mpv_client_api_version")
#pragma comment(linker, "/export:mpv_client_id=libmpv-2.mpv_client_id")
#pragma comment(linker, "/export:mpv_client_name=libmpv-2.mpv_client_name")
#pragma comment(linker, "/export:mpv_command=libmpv-2.mpv_command")
#pragma comment(linker, "/export:mpv_command_async=libmpv-2.mpv_command_async")
#pragma comment(linker, "/export:mpv_command_node=libmpv-2.mpv_command_node")
#pragma comment(linker, "/export:mpv_command_node_async=libmpv-2.mpv_command_node_async")
#pragma comment(linker, "/export:mpv_command_ret=libmpv-2.mpv_command_ret")
#pragma comment(linker, "/export:mpv_command_string=libmpv-2.mpv_command_string")
#pragma comment(linker, "/export:mpv_create=libmpv-2.mpv_create")
#pragma comment(linker, "/export:mpv_create_client=libmpv-2.mpv_create_client")
#pragma comment(linker, "/export:mpv_create_weak_client=libmpv-2.mpv_create_weak_client")
#pragma comment(linker, "/export:mpv_del_property=libmpv-2.mpv_del_property")
#pragma comment(linker, "/export:mpv_destroy=libmpv-2.mpv_destroy")
#pragma comment(linker, "/export:mpv_error_string=libmpv-2.mpv_error_string")
#pragma comment(linker, "/export:mpv_event_name=libmpv-2.mpv_event_name")
#pragma comment(linker, "/export:mpv_event_to_node=libmpv-2.mpv_event_to_node")
#pragma comment(linker, "/export:mpv_free=libmpv-2.mpv_free")
#pragma comment(linker, "/export:mpv_free_node_contents=libmpv-2.mpv_free_node_contents")
#pragma comment(linker, "/export:mpv_get_property=libmpv-2.mpv_get_property")
#pragma comment(linker, "/export:mpv_get_property_async=libmpv-2.mpv_get_property_async")
#pragma comment(linker, "/export:mpv_get_property_osd_string=libmpv-2.mpv_get_property_osd_string")
#pragma comment(linker, "/export:mpv_get_property_string=libmpv-2.mpv_get_property_string")
#pragma comment(linker, "/export:mpv_get_time_ns=libmpv-2.mpv_get_time_ns")
#pragma comment(linker, "/export:mpv_get_time_us=libmpv-2.mpv_get_time_us")
#pragma comment(linker, "/export:mpv_get_wakeup_pipe=libmpv-2.mpv_get_wakeup_pipe")
#pragma comment(linker, "/export:mpv_hook_add=libmpv-2.mpv_hook_add")
#pragma comment(linker, "/export:mpv_hook_continue=libmpv-2.mpv_hook_continue")
#pragma comment(linker, "/export:mpv_load_config_file=libmpv-2.mpv_load_config_file")
#pragma comment(linker, "/export:mpv_observe_property=libmpv-2.mpv_observe_property")
#pragma comment(linker, "/export:mpv_render_context_create=libmpv-2.mpv_render_context_create")
#pragma comment(linker, "/export:mpv_render_context_free=libmpv-2.mpv_render_context_free")
#pragma comment(linker, "/export:mpv_render_context_get_info=libmpv-2.mpv_render_context_get_info")
#pragma comment(linker, "/export:mpv_render_context_render=libmpv-2.mpv_render_context_render")
#pragma comment(linker, "/export:mpv_render_context_report_swap=libmpv-2.mpv_render_context_report_swap")
#pragma comment(linker, "/export:mpv_render_context_set_parameter=libmpv-2.mpv_render_context_set_parameter")
#pragma comment(linker, "/export:mpv_render_context_set_update_callback=libmpv-2.mpv_render_context_set_update_callback")
#pragma comment(linker, "/export:mpv_render_context_update=libmpv-2.mpv_render_context_update")
#pragma comment(linker, "/export:mpv_request_event=libmpv-2.mpv_request_event")
#pragma comment(linker, "/export:mpv_request_log_messages=libmpv-2.mpv_request_log_messages")
#pragma comment(linker, "/export:mpv_set_option=libmpv-2.mpv_set_option")
#pragma comment(linker, "/export:mpv_set_option_string=libmpv-2.mpv_set_option_string")
#pragma comment(linker, "/export:mpv_set_property=libmpv-2.mpv_set_property")
#pragma comment(linker, "/export:mpv_set_property_async=libmpv-2.mpv_set_property_async")
#pragma comment(linker, "/export:mpv_set_property_string=libmpv-2.mpv_set_property_string")
#pragma comment(linker, "/export:mpv_set_wakeup_callback=libmpv-2.mpv_set_wakeup_callback")
#pragma comment(linker, "/export:mpv_stream_cb_add_ro=libmpv-2.mpv_stream_cb_add_ro")
#pragma comment(linker, "/export:mpv_terminate_destroy=libmpv-2.mpv_terminate_destroy")
#pragma comment(linker, "/export:mpv_unobserve_property=libmpv-2.mpv_unobserve_property")
#pragma comment(linker, "/export:mpv_wait_async_requests=libmpv-2.mpv_wait_async_requests")
#pragma comment(linker, "/export:mpv_wait_event=libmpv-2.mpv_wait_event")
#pragma comment(linker, "/export:mpv_wakeup=libmpv-2.mpv_wakeup")

namespace {

using MpvSetOptionStringFn = int (*)(void*, const char*, const char*);
using MpvInitializeFn = int (*)(void*);

std::once_flag g_mpv_once;
HMODULE g_mpv_module = nullptr;
MpvSetOptionStringFn g_mpv_set_option_string = nullptr;
MpvInitializeFn g_mpv_initialize = nullptr;

void EnsureRealLibmpvLoaded() {
  std::call_once(g_mpv_once, []() {
    HMODULE self = nullptr;
    if (GetModuleHandleExW(
            GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
                GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
            reinterpret_cast<LPCWSTR>(&EnsureRealLibmpvLoaded),
            &self) &&
        self != nullptr) {
      std::wstring path(MAX_PATH, L'\0');
      for (;;) {
        DWORD len = GetModuleFileNameW(self, path.data(), static_cast<DWORD>(path.size()));
        if (len == 0) {
          path.clear();
          break;
        }
        if (len < path.size() - 1) {
          path.resize(len);
          break;
        }
        path.resize(path.size() * 2);
      }
      const size_t slash = path.find_last_of(L"\\/");
      if (slash != std::wstring::npos) {
        const std::wstring mpv_path = path.substr(0, slash + 1) + L"libmpv-2.dll";
        g_mpv_module = LoadLibraryW(mpv_path.c_str());
      }
    }
    if (g_mpv_module == nullptr) {
      g_mpv_module = LoadLibraryW(L"libmpv-2.dll");
    }
    if (g_mpv_module != nullptr) {
      g_mpv_set_option_string = reinterpret_cast<MpvSetOptionStringFn>(
          GetProcAddress(g_mpv_module, "mpv_set_option_string"));
      g_mpv_initialize = reinterpret_cast<MpvInitializeFn>(
          GetProcAddress(g_mpv_module, "mpv_initialize"));
    }
  });
}

}  // namespace

extern "C" __declspec(dllexport) int mpv_initialize(void* ctx) {
  EnsureRealLibmpvLoaded();
  if (ctx != nullptr && g_mpv_set_option_string != nullptr) {
    static constexpr const char* kDisabledOptions[] = {
        "load-scripts",
        "config",
        "osc",
        "ytdl",
        "load-stats-overlay",
        "load-console",
        "load-auto-profiles",
        "load-select",
        "load-positioning",
        "load-commands",
        "load-context-menu",
    };
    for (const char* name : kDisabledOptions) {
      g_mpv_set_option_string(ctx, name, "no");
    }
  }
  if (g_mpv_initialize == nullptr) {
    return -1;
  }
  return g_mpv_initialize(ctx);
}

void MediaKitLibsWindowsVideoPluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  EnsureRealLibmpvLoaded();
  std::cout << "package:media_kit_libs_windows_video registered." << std::endl;
}
