#include "flutter_window.h"

#include <algorithm>
#include <optional>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"

namespace {
constexpr UINT kPackageSmokeExitMessage = WM_APP + 0x544;
}

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  HMODULE ffmpeg_runtime = nullptr;
  GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_PIN, L"libffmpegkit.dll",
                     &ffmpeg_runtime);
  device_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "duanju/device",
          &flutter::StandardMethodCodec::GetInstance());
  device_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        if (call.method_name() == "finishPackageSmoke") {
          const auto* code = call.arguments()
                                 ? std::get_if<int32_t>(call.arguments())
                                 : nullptr;
          if (!code || *code < 0 || *code > 255) {
            result->Error("INVALID_EXIT_CODE", "Invalid package smoke exit code.");
            return;
          }
          PostMessage(GetHandle(), kPackageSmokeExitMessage, *code, 0);
          result->Success();
          return;
        }
        if (call.method_name() == "pipResizeBegin") {
          const auto* args = call.arguments()
                                 ? std::get_if<flutter::EncodableMap>(call.arguments())
                                 : nullptr;
          if (!args) {
            result->Error("INVALID_ARGS", "Missing pipResizeBegin arguments.");
            return;
          }
          auto find_string = [&](const char* key) -> std::string {
            auto it = args->find(flutter::EncodableValue(key));
            if (it == args->end()) return std::string();
            const auto* val = std::get_if<std::string>(&it->second);
            return val ? *val : std::string();
          };
          auto find_double = [&](const char* key, double fallback) -> double {
            auto it = args->find(flutter::EncodableValue(key));
            if (it == args->end()) return fallback;
            if (const auto* d = std::get_if<double>(&it->second)) return *d;
            if (const auto* i = std::get_if<int32_t>(&it->second)) {
              return static_cast<double>(*i);
            }
            return fallback;
          };
          const std::string edge = find_string("edge");
          HWND hwnd = GetHandle();
          if (!hwnd || edge.empty() || !::GetWindowRect(hwnd, &pip_resize_start_rect_) ||
              !::GetCursorPos(&pip_resize_anchor_)) {
            result->Success(flutter::EncodableValue(false));
            return;
          }
          HMONITOR monitor =
              ::MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
          const UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
          const double scale = dpi > 0 ? static_cast<double>(dpi) / 96.0 : 1.0;
          const double min_w = find_double("minWidth", 180.0);
          const double min_h = find_double("minHeight", 180.0);
          pip_resize_min_width_ = std::max<LONG>(1, static_cast<LONG>(min_w * scale));
          pip_resize_min_height_ = std::max<LONG>(1, static_cast<LONG>(min_h * scale));
          pip_resize_last_rect_ = pip_resize_start_rect_;
          pip_resize_edge_ = edge;
          pip_resize_active_ = true;
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (call.method_name() == "pipResizeUpdate") {
          ApplyPipResizeUpdate();
          result->Success(flutter::EncodableValue(pip_resize_active_));
          return;
        }
        if (call.method_name() == "pipResizeEnd") {
          if (pip_resize_active_) {
            ApplyPipResizeUpdate();
          }
          pip_resize_active_ = false;
          pip_resize_edge_.clear();
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (call.method_name() != "playbackPower") {
          result->NotImplemented();
          return;
        }
        SYSTEM_POWER_STATUS power{};
        const bool known = GetSystemPowerStatus(&power) != 0;
        MEMORYSTATUSEX memory{};
        memory.dwLength = sizeof(memory);
        const bool memory_known = GlobalMemoryStatusEx(&memory) != 0;
        flutter::EncodableMap values;
        values[flutter::EncodableValue("batterySaver")] =
            flutter::EncodableValue(known && power.SystemStatusFlag == 1);
        values[flutter::EncodableValue("onBattery")] =
            flutter::EncodableValue(!known || power.ACLineStatus != 1);
        values[flutter::EncodableValue("lowMemory")] =
            flutter::EncodableValue(!memory_known || memory.ullTotalPhys < 4ULL * 1024 * 1024 * 1024);
        result->Success(flutter::EncodableValue(values));
      });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::ApplyPipResizeUpdate() {
  if (!pip_resize_active_) return;
  HWND hwnd = GetHandle();
  if (!hwnd) return;
  POINT cursor{};
  if (!::GetCursorPos(&cursor)) return;

  const LONG dx = cursor.x - pip_resize_anchor_.x;
  const LONG dy = cursor.y - pip_resize_anchor_.y;

  LONG left = pip_resize_start_rect_.left;
  LONG top = pip_resize_start_rect_.top;
  LONG right = pip_resize_start_rect_.right;
  LONG bottom = pip_resize_start_rect_.bottom;

  const bool resize_left = pip_resize_edge_ == "left" ||
                           pip_resize_edge_ == "topLeft" ||
                           pip_resize_edge_ == "bottomLeft";
  const bool resize_right = pip_resize_edge_ == "right" ||
                            pip_resize_edge_ == "topRight" ||
                            pip_resize_edge_ == "bottomRight";
  const bool resize_top = pip_resize_edge_ == "top" ||
                          pip_resize_edge_ == "topLeft" ||
                          pip_resize_edge_ == "topRight";
  const bool resize_bottom = pip_resize_edge_ == "bottom" ||
                             pip_resize_edge_ == "bottomLeft" ||
                             pip_resize_edge_ == "bottomRight";

  if (resize_left) {
    left = std::min(pip_resize_start_rect_.left + dx,
                    right - pip_resize_min_width_);
  } else if (resize_right) {
    right = std::max(pip_resize_start_rect_.right + dx,
                     left + pip_resize_min_width_);
  }

  if (resize_top) {
    top = std::min(pip_resize_start_rect_.top + dy,
                   bottom - pip_resize_min_height_);
  } else if (resize_bottom) {
    bottom = std::max(pip_resize_start_rect_.bottom + dy,
                      top + pip_resize_min_height_);
  }

  RECT next_rect{left, top, right, bottom};
  if (::EqualRect(&next_rect, &pip_resize_last_rect_)) {
    return;
  }
  pip_resize_last_rect_ = next_rect;
  ::SetWindowPos(hwnd, nullptr, next_rect.left, next_rect.top,
                 next_rect.right - next_rect.left,
                 next_rect.bottom - next_rect.top,
                 SWP_NOZORDER | SWP_NOACTIVATE);
}

void FlutterWindow::OnDestroy() {
  pip_resize_active_ = false;
  device_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == kPackageSmokeExitMessage) {
    SetQuitOnClose(false);
    Destroy();
    PostQuitMessage(static_cast<int>(wparam));
    return 0;
  }
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_ERASEBKGND:
      return 1;
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
