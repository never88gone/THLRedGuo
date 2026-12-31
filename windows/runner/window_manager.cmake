get_target_property(THL_WM_SOURCE_DIR window_manager_plugin SOURCE_DIR)
set(THL_WM_PATCH_DIR "${CMAKE_CURRENT_BINARY_DIR}/window_manager")

function(thl_wm_replace variable before after)
  string(FIND "${${variable}}" "${before}" index)
  if(index EQUAL -1)
    message(FATAL_ERROR "The window_manager patch must be reviewed for this plugin version: ${before}")
  endif()
  string(REPLACE "${before}" "${after}" content "${${variable}}")
  set(${variable} "${content}" PARENT_SCOPE)
endfunction()

file(MAKE_DIRECTORY "${THL_WM_PATCH_DIR}")

foreach(name IN ITEMS "window_manager.cpp" "window_manager_plugin.cpp")
  set(source "${THL_WM_SOURCE_DIR}/${name}")
  file(READ "${source}" content)
  string(REPLACE "\r\n" "\n" content "${content}")
  if(name STREQUAL "window_manager.cpp")
    thl_wm_replace(content
      "  HWND native_window;"
      "  HWND native_window = nullptr;")
    thl_wm_replace(content
      "const flutter::EncodableValue* ValueOrNull(const flutter::EncodableMap& map,\n                                           const char* key) {\n  auto it = map.find(flutter::EncodableValue(key));\n  if (it == map.end()) {\n    return nullptr;\n  }\n  return &(it->second);\n}"
      "const flutter::EncodableValue* ValueOrNull(const flutter::EncodableMap& map,\n                                           const char* key) {\n  auto it = map.find(flutter::EncodableValue(key));\n  if (it == map.end()) {\n    return nullptr;\n  }\n  return &(it->second);\n}\n\nbool GetBoolArg(const flutter::EncodableMap& map, const char* key, bool fallback = false) {\n  if (const auto* val = ValueOrNull(map, key)) {\n    if (const auto* b = std::get_if<bool>(val)) return *b;\n  }\n  return fallback;\n}\n\nint GetIntArg(const flutter::EncodableMap& map, const char* key, int fallback = 0) {\n  if (const auto* val = ValueOrNull(map, key)) {\n    if (const auto* i = std::get_if<int>(val)) return *i;\n    if (const auto* i64 = std::get_if<int64_t>(val)) return static_cast<int>(*i64);\n  }\n  return fallback;\n}\n\ndouble GetDoubleArg(const flutter::EncodableMap& map, const char* key, double fallback = 0.0) {\n  if (const auto* val = ValueOrNull(map, key)) {\n    if (const auto* d = std::get_if<double>(val)) return *d;\n    if (const auto* i = std::get_if<int>(val)) return static_cast<double>(*i);\n    if (const auto* i64 = std::get_if<int64_t>(val)) return static_cast<double>(*i64);\n  }\n  return fallback;\n}")
    thl_wm_replace(content
      "void WindowManager::ForceRefresh() {\n  HWND hWnd = GetMainWindow();"
      "void WindowManager::ForceRefresh() {\n  HWND hWnd = GetMainWindow();\n  if (!::IsWindow(hWnd)) return;")
    thl_wm_replace(content
      "void WindowManager::ForceChildRefresh() {\n  HWND hWnd = GetWindow(GetMainWindow(), GW_CHILD);"
      "void WindowManager::ForceChildRefresh() {\n  HWND mainWnd = GetMainWindow();\n  if (!::IsWindow(mainWnd)) return;\n  HWND hWnd = GetWindow(mainWnd, GW_CHILD);\n  if (!::IsWindow(hWnd)) return;")
    thl_wm_replace(content
      "void WindowManager::SetAsFrameless() {\n  is_frameless_ = true;\n  HWND hWnd = GetMainWindow();"
      "void WindowManager::SetAsFrameless() {\n  is_frameless_ = true;\n  HWND hWnd = GetMainWindow();\n  if (!::IsWindow(hWnd)) return;")
    thl_wm_replace(content
      "void WindowManager::Close() {\n  HWND hWnd = GetMainWindow();\n  PostMessage(hWnd, WM_SYSCOMMAND, SC_CLOSE, 0);\n}"
      "void WindowManager::Close() {\n  HWND hWnd = GetMainWindow();\n  if (::IsWindow(hWnd)) PostMessage(hWnd, WM_SYSCOMMAND, SC_CLOSE, 0);\n}")
    thl_wm_replace(content
      "void WindowManager::SetPreventClose(const flutter::EncodableMap& args) {\n  is_prevent_close_ =\n      std::get<bool>(args.at(flutter::EncodableValue(\"isPreventClose\")));\n}"
      "void WindowManager::SetPreventClose(const flutter::EncodableMap& args) {\n  is_prevent_close_ = GetBoolArg(args, \"isPreventClose\", false);\n}")
    thl_wm_replace(content
      "void WindowManager::Focus() {\n  HWND hWnd = GetMainWindow();"
      "void WindowManager::Focus() {\n  HWND hWnd = GetMainWindow();\n  if (!::IsWindow(hWnd)) return;")
    thl_wm_replace(content
      "void WindowManager::Blur() {\n  HWND hWnd = GetMainWindow();"
      "void WindowManager::Blur() {\n  HWND hWnd = GetMainWindow();\n  if (!::IsWindow(hWnd)) return;")
    thl_wm_replace(content
      "bool WindowManager::IsFocused() {\n  return GetMainWindow() == GetForegroundWindow();\n}"
      "bool WindowManager::IsFocused() {\n  HWND hWnd = GetMainWindow();\n  return ::IsWindow(hWnd) && hWnd == GetForegroundWindow();\n}")
    thl_wm_replace(content
      "void WindowManager::Show() {\n  HWND hWnd = GetMainWindow();"
      "void WindowManager::Show() {\n  HWND hWnd = GetMainWindow();\n  if (!::IsWindow(hWnd)) return;")
    thl_wm_replace(content
      "void WindowManager::Hide() {\n  ShowWindow(GetMainWindow(), SW_HIDE);\n}"
      "void WindowManager::Hide() {\n  HWND hWnd = GetMainWindow();\n  if (::IsWindow(hWnd)) ShowWindow(hWnd, SW_HIDE);\n}")
    thl_wm_replace(content
      "bool WindowManager::IsVisible() {\n  bool isVisible = IsWindowVisible(GetMainWindow());\n  return isVisible;\n}"
      "bool WindowManager::IsVisible() {\n  HWND hWnd = GetMainWindow();\n  return ::IsWindow(hWnd) && IsWindowVisible(hWnd);\n}")
    thl_wm_replace(content
      "bool WindowManager::IsMaximized() {\n  HWND mainWindow = GetMainWindow();\n  WINDOWPLACEMENT windowPlacement;\n  GetWindowPlacement(mainWindow, &windowPlacement);"
      "bool WindowManager::IsMaximized() {\n  HWND mainWindow = GetMainWindow();\n  if (!::IsWindow(mainWindow)) return false;\n  WINDOWPLACEMENT windowPlacement{};\n  windowPlacement.length = sizeof(WINDOWPLACEMENT);\n  if (!GetWindowPlacement(mainWindow, &windowPlacement)) return false;")
    thl_wm_replace(content
      "void WindowManager::Maximize(const flutter::EncodableMap& args) {\n  bool vertically =\n      std::get<bool>(args.at(flutter::EncodableValue(\"vertically\")));\n\n  HWND hwnd = GetMainWindow();\n  WINDOWPLACEMENT windowPlacement;\n  GetWindowPlacement(hwnd, &windowPlacement);"
      "void WindowManager::Maximize(const flutter::EncodableMap& args) {\n  bool vertically = GetBoolArg(args, \"vertically\", false);\n\n  HWND hwnd = GetMainWindow();\n  if (!::IsWindow(hwnd)) return;\n  WINDOWPLACEMENT windowPlacement{};\n  windowPlacement.length = sizeof(WINDOWPLACEMENT);\n  GetWindowPlacement(hwnd, &windowPlacement);")
    thl_wm_replace(content
      "void WindowManager::Unmaximize() {\n  HWND mainWindow = GetMainWindow();\n  WINDOWPLACEMENT windowPlacement;\n  GetWindowPlacement(mainWindow, &windowPlacement);"
      "void WindowManager::Unmaximize() {\n  HWND mainWindow = GetMainWindow();\n  if (!::IsWindow(mainWindow)) return;\n  WINDOWPLACEMENT windowPlacement{};\n  windowPlacement.length = sizeof(WINDOWPLACEMENT);\n  GetWindowPlacement(mainWindow, &windowPlacement);")
    thl_wm_replace(content
      "bool WindowManager::IsMinimized() {\n  HWND mainWindow = GetMainWindow();\n  WINDOWPLACEMENT windowPlacement;\n  GetWindowPlacement(mainWindow, &windowPlacement);"
      "bool WindowManager::IsMinimized() {\n  HWND mainWindow = GetMainWindow();\n  if (!::IsWindow(mainWindow)) return false;\n  WINDOWPLACEMENT windowPlacement{};\n  windowPlacement.length = sizeof(WINDOWPLACEMENT);\n  if (!GetWindowPlacement(mainWindow, &windowPlacement)) return false;")
    thl_wm_replace(content
      "  HWND mainWindow = GetMainWindow();\n  WINDOWPLACEMENT windowPlacement;\n  GetWindowPlacement(mainWindow, &windowPlacement);\n\n  if (windowPlacement.showCmd != SW_SHOWMINIMIZED) {"
      "  HWND mainWindow = GetMainWindow();\n  if (!::IsWindow(mainWindow)) return;\n  WINDOWPLACEMENT windowPlacement{};\n  windowPlacement.length = sizeof(WINDOWPLACEMENT);\n  GetWindowPlacement(mainWindow, &windowPlacement);\n\n  if (windowPlacement.showCmd != SW_SHOWMINIMIZED) {")
    thl_wm_replace(content
      "void WindowManager::Restore() {\n  HWND mainWindow = GetMainWindow();\n  WINDOWPLACEMENT windowPlacement;\n  GetWindowPlacement(mainWindow, &windowPlacement);"
      "void WindowManager::Restore() {\n  HWND mainWindow = GetMainWindow();\n  if (!::IsWindow(mainWindow)) return;\n  WINDOWPLACEMENT windowPlacement{};\n  windowPlacement.length = sizeof(WINDOWPLACEMENT);\n  GetWindowPlacement(mainWindow, &windowPlacement);")
    thl_wm_replace(content
      "void WindowManager::SetFullScreen(const flutter::EncodableMap& args) {\n  bool isFullScreen =\n      std::get<bool>(args.at(flutter::EncodableValue(\"isFullScreen\")));\n\n  HWND mainWindow = GetMainWindow();"
      "void WindowManager::SetFullScreen(const flutter::EncodableMap& args) {\n  bool isFullScreen = GetBoolArg(args, \"isFullScreen\", false);\n\n  HWND mainWindow = GetMainWindow();\n  if (!::IsWindow(mainWindow)) return;")
    thl_wm_replace(content
      "void WindowManager::SetAspectRatio(const flutter::EncodableMap& args) {\n  aspect_ratio_ =\n      std::get<double>(args.at(flutter::EncodableValue(\"aspectRatio\")));\n}"
      "void WindowManager::SetAspectRatio(const flutter::EncodableMap& args) {\n  aspect_ratio_ = GetDoubleArg(args, \"aspectRatio\", 0.0);\n}")
    thl_wm_replace(content
      "  int backgroundColorA =\n      std::get<int>(args.at(flutter::EncodableValue(\"backgroundColorA\")));\n  int backgroundColorR =\n      std::get<int>(args.at(flutter::EncodableValue(\"backgroundColorR\")));\n  int backgroundColorG =\n      std::get<int>(args.at(flutter::EncodableValue(\"backgroundColorG\")));\n  int backgroundColorB =\n      std::get<int>(args.at(flutter::EncodableValue(\"backgroundColorB\")));"
      "  int backgroundColorA = GetIntArg(args, \"backgroundColorA\", 255);\n  int backgroundColorR = GetIntArg(args, \"backgroundColorR\", 0);\n  int backgroundColorG = GetIntArg(args, \"backgroundColorG\", 0);\n  int backgroundColorB = GetIntArg(args, \"backgroundColorB\", 0);")
    thl_wm_replace(content
      "  HWND hWnd = GetMainWindow();\n  const HINSTANCE hModule = LoadLibrary(TEXT(\"user32.dll\"));"
      "  HWND hWnd = GetMainWindow();\n  if (!::IsWindow(hWnd)) return;\n  const HINSTANCE hModule = LoadLibrary(TEXT(\"user32.dll\"));")
    thl_wm_replace(content
      "flutter::EncodableMap WindowManager::GetBounds(\n    const flutter::EncodableMap& args) {\n  HWND hwnd = GetMainWindow();\n  double devicePixelRatio =\n      std::get<double>(args.at(flutter::EncodableValue(\"devicePixelRatio\")));\n\n  flutter::EncodableMap resultMap = flutter::EncodableMap();\n  RECT rect;\n  if (GetWindowRect(hwnd, &rect)) {"
      "flutter::EncodableMap WindowManager::GetBounds(\n    const flutter::EncodableMap& args) {\n  HWND hwnd = GetMainWindow();\n  double devicePixelRatio = GetDoubleArg(args, \"devicePixelRatio\", 1.0);\n  if (devicePixelRatio <= 0.0) devicePixelRatio = 1.0;\n\n  flutter::EncodableMap resultMap = flutter::EncodableMap();\n  RECT rect;\n  if (::IsWindow(hwnd) && GetWindowRect(hwnd, &rect)) {")
    thl_wm_replace(content
      "void WindowManager::SetBounds(const flutter::EncodableMap& args) {\n  HWND hwnd = GetMainWindow();\n\n  double devicePixelRatio =\n      std::get<double>(args.at(flutter::EncodableValue(\"devicePixelRatio\")));"
      "void WindowManager::SetBounds(const flutter::EncodableMap& args) {\n  HWND hwnd = GetMainWindow();\n  if (!::IsWindow(hwnd)) return;\n\n  double devicePixelRatio = GetDoubleArg(args, \"devicePixelRatio\", 1.0);\n  if (devicePixelRatio <= 0.0) devicePixelRatio = 1.0;")
    thl_wm_replace(content
      "void WindowManager::SetMinimumSize(const flutter::EncodableMap& args) {\n  double devicePixelRatio =\n      std::get<double>(args.at(flutter::EncodableValue(\"devicePixelRatio\")));\n  double width = std::get<double>(args.at(flutter::EncodableValue(\"width\")));\n  double height = std::get<double>(args.at(flutter::EncodableValue(\"height\")));"
      "void WindowManager::SetMinimumSize(const flutter::EncodableMap& args) {\n  double devicePixelRatio = GetDoubleArg(args, \"devicePixelRatio\", 1.0);\n  double width = GetDoubleArg(args, \"width\", 0.0);\n  double height = GetDoubleArg(args, \"height\", 0.0);")
    thl_wm_replace(content
      "void WindowManager::SetMaximumSize(const flutter::EncodableMap& args) {\n  double devicePixelRatio =\n      std::get<double>(args.at(flutter::EncodableValue(\"devicePixelRatio\")));\n  double width = std::get<double>(args.at(flutter::EncodableValue(\"width\")));\n  double height = std::get<double>(args.at(flutter::EncodableValue(\"height\")));"
      "void WindowManager::SetMaximumSize(const flutter::EncodableMap& args) {\n  double devicePixelRatio = GetDoubleArg(args, \"devicePixelRatio\", 1.0);\n  double width = GetDoubleArg(args, \"width\", -1.0);\n  double height = GetDoubleArg(args, \"height\", -1.0);")
    thl_wm_replace(content
      "  std::string title_bar_style_ = \"normal\";"
      "  std::string title_bar_style_ = \"hidden\";")
    thl_wm_replace(content
      "  if (isFullScreen) {  // Set to fullscreen\n    // ::SendMessage(mainWindow, WM_SYSCOMMAND, SC_MAXIMIZE, 0);\n    if (!is_frameless_) {\n      auto monitor = MONITORINFO{};\n      auto placement = WINDOWPLACEMENT{};\n      monitor.cbSize = sizeof(MONITORINFO);\n      placement.length = sizeof(WINDOWPLACEMENT);\n      ::GetWindowPlacement(mainWindow, &placement);\n      ::GetMonitorInfo(\n          ::MonitorFromWindow(mainWindow, MONITOR_DEFAULTTONEAREST), &monitor);\n      if (!g_maximized_before_fullscreen) {\n        SetAsFrameless();\n      }\n      ::SetWindowLongPtr(\n          mainWindow, GWL_STYLE,\n          g_style_before_fullscreen & ~(WS_THICKFRAME | WS_MAXIMIZEBOX));\n      ::SetWindowPos(mainWindow, HWND_TOP, monitor.rcMonitor.left,\n                     monitor.rcMonitor.top, 0, 0,\n                     SWP_NOSIZE | SWP_NOOWNERZORDER | SWP_FRAMECHANGED);\n      ::SetWindowPos(mainWindow, HWND_TOP, 0, 0,\n                     monitor.rcMonitor.right - monitor.rcMonitor.left,\n                     monitor.rcMonitor.bottom - monitor.rcMonitor.top,\n                     SWP_NOMOVE | SWP_NOOWNERZORDER | SWP_FRAMECHANGED);\n    }"
      "  if (isFullScreen) {  // Set to fullscreen\n    if (!is_frameless_ || g_maximized_before_fullscreen) {\n      auto monitor = MONITORINFO{};\n      monitor.cbSize = sizeof(MONITORINFO);\n      ::GetMonitorInfo(\n          ::MonitorFromWindow(mainWindow, MONITOR_DEFAULTTONEAREST), &monitor);\n      is_frameless_ = true;\n      MARGINS zeroMargins = {0, 0, 0, 0};\n      ::DwmExtendFrameIntoClientArea(mainWindow, &zeroMargins);\n      ::SetWindowLongPtr(\n          mainWindow, GWL_STYLE,\n          g_style_before_fullscreen &\n              ~(WS_CAPTION | WS_THICKFRAME | WS_MAXIMIZEBOX));\n      ::SetWindowPos(mainWindow, HWND_TOP, monitor.rcMonitor.left,\n                     monitor.rcMonitor.top,\n                     monitor.rcMonitor.right - monitor.rcMonitor.left,\n                     monitor.rcMonitor.bottom - monitor.rcMonitor.top,\n                     SWP_NOOWNERZORDER | SWP_FRAMECHANGED);\n    }")
    thl_wm_replace(content
      "      // restore titlebar style\n      title_bar_style_ = g_title_bar_style_before_fullscreen;\n      is_frameless_ = false;\n      MARGINS margins = {0, 0, 0, 0};\n      RECT rect1;\n      GetWindowRect(mainWindow, &rect1);\n      DwmExtendFrameIntoClientArea(mainWindow, &margins);\n      SetWindowPos(mainWindow, nullptr, rect1.left, rect1.top, 0, 0,\n                   SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_NOMOVE | SWP_NOSIZE |\n                       SWP_FRAMECHANGED);"
      "      // restore titlebar style\n      title_bar_style_ = g_title_bar_style_before_fullscreen;\n      is_frameless_ = false;\n      MARGINS margins =\n          title_bar_style_ == \"hidden\" ? MARGINS{0, 0, 1, 0} : MARGINS{0, 0, 0, 0};\n      RECT rect1;\n      GetWindowRect(mainWindow, &rect1);\n      DwmExtendFrameIntoClientArea(mainWindow, &margins);\n      SetWindowPos(mainWindow, nullptr, rect1.left, rect1.top, 0, 0,\n                   SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_NOMOVE | SWP_NOSIZE |\n                       SWP_FRAMECHANGED);")
    thl_wm_replace(content
      "  // Enables the ability to go from setAsFrameless() to\n  // TitleBarStyle.normal/hidden\n  is_frameless_ = false;\n\n  MARGINS margins = {0, 0, 0, 0};"
      "  // Enables the ability to go from setAsFrameless() to\n  // TitleBarStyle.normal/hidden\n  is_frameless_ = false;\n\n  MARGINS margins =\n      title_bar_style_ == \"hidden\" ? MARGINS{0, 0, 1, 0} : MARGINS{0, 0, 0, 0};")
    thl_wm_replace(content
      "void WindowManager::SetBrightness(const flutter::EncodableMap& args) {\n  DWORD light_mode;\n  DWORD light_mode_size = sizeof(light_mode);\n  LSTATUS result =\n      RegGetValue(HKEY_CURRENT_USER, kGetPreferredBrightnessRegKey,\n                  kGetPreferredBrightnessRegValue, RRF_RT_REG_DWORD, nullptr,\n                  &light_mode, &light_mode_size);\n\n  if (result == ERROR_SUCCESS) {\n    std::string brightness =\n        std::get<std::string>(args.at(flutter::EncodableValue(\"brightness\")));\n    HWND hWnd = GetMainWindow();\n    BOOL enable_dark_mode = light_mode == 0 && brightness == \"dark\";\n    DwmSetWindowAttribute(hWnd, DWMWA_USE_IMMERSIVE_DARK_MODE,\n                          &enable_dark_mode, sizeof(enable_dark_mode));\n  }\n}"
      "void WindowManager::SetBrightness(const flutter::EncodableMap& args) {\n  std::string brightness;\n  if (const auto* val = ValueOrNull(args, \"brightness\")) {\n    if (const auto* s = std::get_if<std::string>(val)) brightness = *s;\n  }\n  HWND hWnd = GetMainWindow();\n  if (!::IsWindow(hWnd)) return;\n  BOOL enable_dark_mode = brightness == \"dark\";\n  DwmSetWindowAttribute(hWnd, DWMWA_USE_IMMERSIVE_DARK_MODE,\n                        &enable_dark_mode, sizeof(enable_dark_mode));\n}")
  elseif(name STREQUAL "window_manager_plugin.cpp")
    thl_wm_replace(content
      "#include <windows.h>"
      "#include <windows.h>\n#include <shellapi.h>\n#include <algorithm>\n#include <cmath>")
    thl_wm_replace(content
      "bool IsWindows11OrGreater() {\n  DWORD dwVersion = 0;\n  DWORD dwBuild = 0;\n\n#pragma warning(push)\n#pragma warning(disable : 4996)\n  dwVersion = GetVersion();\n  // Get the build number.\n  if (dwVersion < 0x80000000)\n    dwBuild = (DWORD)(HIWORD(dwVersion));\n#pragma warning(pop)\n\n  return dwBuild < 22000;\n}"
      "bool IsWindows11OrGreater() {\n  using RtlGetVersionFn = LONG(WINAPI*)(OSVERSIONINFOEXW*);\n  HMODULE ntdll = ::GetModuleHandleW(L\"ntdll.dll\");\n  if (ntdll != nullptr) {\n    auto rtl_get_version =\n        reinterpret_cast<RtlGetVersionFn>(::GetProcAddress(ntdll, \"RtlGetVersion\"));\n    if (rtl_get_version != nullptr) {\n      OSVERSIONINFOEXW osvi{};\n      osvi.dwOSVersionInfoSize = sizeof(osvi);\n      if (rtl_get_version(&osvi) == 0) {\n        return osvi.dwMajorVersion >= 10 && osvi.dwBuildNumber >= 22000;\n      }\n    }\n  }\n  return false;\n}")
    thl_wm_replace(content
      "  if (wParam && message == WM_NCCALCSIZE) {\n    if (window_manager->IsFullScreen() &&\n        window_manager->title_bar_style_ != \"normal\") {\n      if (window_manager->is_frameless_) {\n        adjustNCCALCSIZE(hWnd, reinterpret_cast<NCCALCSIZE_PARAMS*>(lParam));\n      }\n      return 0;\n    }\n    // This must always be before handling title_bar_style_ == \"hidden\" so\n    // the `if TitleBarStyle.hidden` doesn't get executed.\n    if (window_manager->is_frameless_) {\n      if (window_manager->IsMaximized()) {\n        adjustNCCALCSIZE(hWnd, reinterpret_cast<NCCALCSIZE_PARAMS*>(lParam));\n      }\n      return 0;\n    }\n\n    // This must always be last.\n    if (wParam && window_manager->title_bar_style_ == \"hidden\") {\n      if (window_manager->IsMaximized()) {\n        // Adjust the borders when maximized so the app isn't cut off\n        adjustNCCALCSIZE(hWnd, reinterpret_cast<NCCALCSIZE_PARAMS*>(lParam));\n      } else {\n        NCCALCSIZE_PARAMS* sz = reinterpret_cast<NCCALCSIZE_PARAMS*>(lParam);\n        // on windows 10, if set to 0, there's a white line at the top\n        // of the app and I've yet to find a way to remove that.\n        sz->rgrc[0].top += IsWindows11OrGreater() ? 0 : 1;\n        // The following lines are required for resizing the window.\n        // https://github.com/leanflutter/window_manager/issues/483\n        sz->rgrc[0].right -= 8;\n        sz->rgrc[0].bottom -= 8;\n        sz->rgrc[0].left -= -8;\n      }\n\n      // Previously (WVR_HREDRAW | WVR_VREDRAW), but returning 0 or 1 doesn't\n      // actually break anything so I've set it to 0. Unless someone pointed a\n      // problem in the future.\n      return 0;\n    }\n  } else if (message == WM_NCHITTEST) {\n    if (!window_manager->is_resizable_) {\n      return HTNOWHERE;\n    }\n  }"
      "  if (wParam && message == WM_NCCALCSIZE) {\n    if (window_manager->IsFullScreen() &&\n        window_manager->title_bar_style_ != \"normal\") {\n      NCCALCSIZE_PARAMS* sz = reinterpret_cast<NCCALCSIZE_PARAMS*>(lParam);\n      HMONITOR monitor = MonitorFromRect(&sz->rgrc[0], MONITOR_DEFAULTTONEAREST);\n      if (monitor != NULL) {\n        MONITORINFO monitorInfo{};\n        monitorInfo.cbSize = sizeof(MONITORINFO);\n        if (TRUE == GetMonitorInfo(monitor, &monitorInfo)) {\n          sz->rgrc[0] = monitorInfo.rcMonitor;\n        }\n      }\n      return 0;\n    }\n    if (window_manager->is_frameless_ ||\n        window_manager->title_bar_style_ == \"hidden\") {\n      if (window_manager->IsMaximized()) {\n        adjustNCCALCSIZE(hWnd, reinterpret_cast<NCCALCSIZE_PARAMS*>(lParam));\n      }\n      return 0;\n    }\n  } else if (message == WM_NCHITTEST) {\n    if (!window_manager->is_resizable_) {\n      return HTNOWHERE;\n    }\n    if (window_manager->title_bar_style_ == \"hidden\" &&\n        !window_manager->is_frameless_ && !window_manager->IsMaximized() &&\n        !window_manager->IsFullScreen()) {\n      RECT wr{};\n      if (::GetWindowRect(hWnd, &wr)) {\n        const double scale =\n            window_manager->pixel_ratio_ > 0 ? window_manager->pixel_ratio_ : 1.0;\n        const int edge = std::max<int>(5, static_cast<int>(std::round(6.0 * scale)));\n        const int top_edge =\n            std::max<int>(4, static_cast<int>(std::round(5.0 * scale)));\n        const int x = static_cast<int>(static_cast<short>(LOWORD(lParam)));\n        const int y = static_cast<int>(static_cast<short>(HIWORD(lParam)));\n        const bool on_left = x >= wr.left && x < wr.left + edge;\n        const bool on_right = x < wr.right && x >= wr.right - edge;\n        const bool on_top = y >= wr.top && y < wr.top + top_edge;\n        const bool on_bottom = y < wr.bottom && y >= wr.bottom - edge;\n        if (on_top && on_left) return HTTOPLEFT;\n        if (on_top && on_right) return HTTOPRIGHT;\n        if (on_bottom && on_left) return HTBOTTOMLEFT;\n        if (on_bottom && on_right) return HTBOTTOMRIGHT;\n        if (on_top) return HTTOP;\n        if (on_bottom) return HTBOTTOM;\n        if (on_left) return HTLEFT;\n        if (on_right) return HTRIGHT;\n      }\n    }\n  }")
    thl_wm_replace(content
      "#include \"window_manager.cpp\""
      "#include \"${THL_WM_PATCH_DIR}/window_manager.cpp\"")
    thl_wm_replace(content
      "  int window_proc_id = -1;"
      "  int window_proc_id = -1;\n  bool destroyed_ = false;\n  bool closing_ = false;")
    thl_wm_replace(content
      "WindowManagerPlugin::~WindowManagerPlugin() {\n  registrar->UnregisterTopLevelWindowProcDelegate(window_proc_id);\n  channel = nullptr;\n}"
      "WindowManagerPlugin::~WindowManagerPlugin() {\n  destroyed_ = true;\n  closing_ = true;\n  if (registrar != nullptr && window_proc_id != -1) {\n    registrar->UnregisterTopLevelWindowProcDelegate(window_proc_id);\n    window_proc_id = -1;\n  }\n  channel = nullptr;\n  delete window_manager;\n  window_manager = nullptr;\n}")
    thl_wm_replace(content
      "void WindowManagerPlugin::_EmitEvent(std::string eventName) {\n  if (channel == nullptr)\n    return;"
      "void WindowManagerPlugin::_EmitEvent(std::string eventName) {\n  if (destroyed_ || closing_ || channel == nullptr || window_manager == nullptr ||\n      !::IsWindow(window_manager->native_window))\n    return;")
    thl_wm_replace(content
      "std::optional<LRESULT> WindowManagerPlugin::HandleWindowProc(HWND hWnd,\n                                                             UINT message,\n                                                             WPARAM wParam,\n                                                             LPARAM lParam) {\n  std::optional<LRESULT> result = std::nullopt;"
      "std::optional<LRESULT> WindowManagerPlugin::HandleWindowProc(HWND hWnd,\n                                                             UINT message,\n                                                             WPARAM wParam,\n                                                             LPARAM lParam) {\n  std::optional<LRESULT> result = std::nullopt;\n  if (destroyed_ || window_manager == nullptr) {\n    return result;\n  }\n  if (message == WM_DESTROY || message == WM_NCDESTROY) {\n    destroyed_ = true;\n    closing_ = true;\n    return result;\n  }\n  if (!::IsWindow(window_manager->native_window)) {\n    return result;\n  }")
    thl_wm_replace(content
      "  } else if (message == WM_CLOSE) {\n    _EmitEvent(\"close\");\n    if (window_manager->IsPreventClose()) {\n      return -1;\n    }"
      "  } else if (message == WM_CLOSE) {\n    _EmitEvent(\"close\");\n    if (window_manager->IsPreventClose()) {\n      return -1;\n    }\n    closing_ = true;")
    thl_wm_replace(content
      "  std::string method_name = method_call.method_name();\n\n  if (method_name.compare(\"ensureInitialized\") == 0) {\n    window_manager->native_window =\n        ::GetAncestor(registrar->GetView()->GetNativeWindow(), GA_ROOT);\n    result->Success(flutter::EncodableValue(true));"
      "  std::string method_name = method_call.method_name();\n  if (destroyed_ || window_manager == nullptr) {\n    result->Success(flutter::EncodableValue(false));\n    return;\n  }\n  static const flutter::EncodableMap kEmptyArgs;\n  auto safe_args = [&method_call]() -> const flutter::EncodableMap& {\n    if (method_call.arguments()) {\n      if (const auto* m = std::get_if<flutter::EncodableMap>(method_call.arguments())) {\n        return *m;\n      }\n    }\n    return kEmptyArgs;\n  };\n\n  if (method_name.compare(\"ensureInitialized\") == 0) {\n    auto* view = registrar ? registrar->GetView() : nullptr;\n    HWND view_hwnd = view ? view->GetNativeWindow() : nullptr;\n    window_manager->native_window =\n        view_hwnd ? ::GetAncestor(view_hwnd, GA_ROOT) : nullptr;\n    result->Success(flutter::EncodableValue(window_manager->native_window != nullptr));")
    string(REPLACE
      "std::get<flutter::EncodableMap>(*method_call.arguments())"
      "safe_args()"
      content "${content}")
  endif()
  set(destination "${THL_WM_PATCH_DIR}/${name}")
  set(previous "")
  if(EXISTS "${destination}")
    file(READ "${destination}" previous)
  endif()
  if(NOT content STREQUAL previous)
    file(WRITE "${destination}" "${content}")
  endif()
endforeach()

get_target_property(THL_WM_SOURCES window_manager_plugin SOURCES)
set(THL_WM_PATCHED_SOURCES)
foreach(source IN LISTS THL_WM_SOURCES)
  get_filename_component(name "${source}" NAME)
  if(EXISTS "${THL_WM_PATCH_DIR}/${name}")
    list(APPEND THL_WM_PATCHED_SOURCES "${THL_WM_PATCH_DIR}/${name}")
  elseif(IS_ABSOLUTE "${source}" OR source MATCHES "^\\$<")
    list(APPEND THL_WM_PATCHED_SOURCES "${source}")
  else()
    list(APPEND THL_WM_PATCHED_SOURCES "${THL_WM_SOURCE_DIR}/${source}")
  endif()
endforeach()
set_property(TARGET window_manager_plugin PROPERTY SOURCES "${THL_WM_PATCHED_SOURCES}")
target_include_directories(window_manager_plugin BEFORE PRIVATE "${THL_WM_PATCH_DIR}" "${THL_WM_SOURCE_DIR}")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS
  "${THL_WM_SOURCE_DIR}/window_manager.cpp"
  "${THL_WM_SOURCE_DIR}/window_manager_plugin.cpp")
