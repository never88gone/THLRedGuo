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
  elseif(name STREQUAL "window_manager_plugin.cpp")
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
