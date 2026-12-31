#include "flutter_window.h"

#include <commctrl.h>
#include <dwmapi.h>
#include <windowsx.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <optional>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"

namespace {
constexpr UINT kPackageSmokeExitMessage = WM_APP + 0x544;

int HitTestResizeBorder(HWND parent, POINT screen_pt, int edge, int top_edge) {
  RECT wr{};
  if (!::GetWindowRect(parent, &wr)) return HTNOWHERE;
  const bool on_left = screen_pt.x >= wr.left && screen_pt.x < wr.left + edge;
  const bool on_right = screen_pt.x < wr.right && screen_pt.x >= wr.right - edge;
  const bool on_top = screen_pt.y >= wr.top && screen_pt.y < wr.top + top_edge;
  const bool on_bottom =
      screen_pt.y < wr.bottom && screen_pt.y >= wr.bottom - edge;

  if (on_top && on_left) return HTTOPLEFT;
  if (on_top && on_right) return HTTOPRIGHT;
  if (on_bottom && on_left) return HTBOTTOMLEFT;
  if (on_bottom && on_right) return HTBOTTOMRIGHT;
  if (on_top) return HTTOP;
  if (on_bottom) return HTBOTTOM;
  if (on_left) return HTLEFT;
  if (on_right) return HTRIGHT;
  return HTNOWHERE;
}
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
        if (call.method_name() == "setPipMode") {
          bool active = false;
          if (const auto* b = call.arguments()
                                  ? std::get_if<bool>(call.arguments())
                                  : nullptr) {
            active = *b;
          }
          pip_mode_active_ = active;
          result->Success(flutter::EncodableValue(true));
          return;
        }
        if (call.method_name() == "syncWindowTheme") {
          const auto* args = call.arguments()
                                 ? std::get_if<flutter::EncodableMap>(call.arguments())
                                 : nullptr;
          if (!args) {
            result->Error("INVALID_ARGS", "Missing syncWindowTheme arguments.");
            return;
          }
          bool dark = false;
          auto dark_it = args->find(flutter::EncodableValue("dark"));
          if (dark_it != args->end()) {
            if (const auto* b = std::get_if<bool>(&dark_it->second)) {
              dark = *b;
            }
          }
          int64_t argb = dark ? 0xFF0C0D10 : 0xFFF3F4F7;
          auto color_it = args->find(flutter::EncodableValue("color"));
          if (color_it != args->end()) {
            if (const auto* i32 = std::get_if<int32_t>(&color_it->second)) {
              argb = static_cast<uint32_t>(*i32);
            } else if (const auto* i64 =
                           std::get_if<int64_t>(&color_it->second)) {
              argb = *i64;
            }
          }
          const BYTE r = static_cast<BYTE>((argb >> 16) & 0xFF);
          const BYTE g = static_cast<BYTE>((argb >> 8) & 0xFF);
          const BYTE b = static_cast<BYTE>(argb & 0xFF);
          ApplyTheme(dark, RGB(r, g, b));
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
  child_view_hwnd_ = flutter_controller_->view()->GetNativeWindow();
  SetChildContent(child_view_hwnd_);
  if (child_view_hwnd_ != nullptr) {
    ::SetWindowSubclass(child_view_hwnd_, ChildViewSubclassProc, 1,
                        reinterpret_cast<DWORD_PTR>(this));
  }
  if (HWND hwnd = GetHandle()) {
    const MARGINS shadow_margins{0, 0, 1, 0};
    ::DwmExtendFrameIntoClientArea(hwnd, &shadow_margins);
    ::SetWindowPos(hwnd, nullptr, 0, 0, 0, 0,
                   SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_NOMOVE | SWP_NOSIZE |
                       SWP_NOACTIVATE | SWP_FRAMECHANGED);
  }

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

LRESULT CALLBACK FlutterWindow::ChildViewSubclassProc(
    HWND hwnd,
    UINT message,
    WPARAM wparam,
    LPARAM lparam,
    UINT_PTR subclass_id,
    DWORD_PTR ref_data) {
  auto* self = reinterpret_cast<FlutterWindow*>(ref_data);
  if (message == WM_NCDESTROY) {
    ::RemoveWindowSubclass(hwnd, ChildViewSubclassProc, subclass_id);
    if (self != nullptr && self->child_view_hwnd_ == hwnd) {
      self->child_view_hwnd_ = nullptr;
    }
    return ::DefSubclassProc(hwnd, message, wparam, lparam);
  }
  if (message == WM_NCHITTEST && self != nullptr && !self->pip_mode_active_ &&
      !self->pip_resize_active_) {
    const LRESULT hit = ::DefSubclassProc(hwnd, message, wparam, lparam);
    if (hit == HTCLIENT) {
      HWND parent = self->GetHandle();
      if (parent != nullptr && !::IsZoomed(parent) && !::IsIconic(parent) &&
          (::GetWindowLongPtr(parent, GWL_STYLE) & WS_THICKFRAME) != 0) {
        HMONITOR monitor =
            ::MonitorFromWindow(parent, MONITOR_DEFAULTTONEAREST);
        const UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
        const double scale = dpi > 0 ? static_cast<double>(dpi) / 96.0 : 1.0;
        const int edge = std::max<int>(5, static_cast<int>(std::round(6.0 * scale)));
        const int top_edge =
            std::max<int>(4, static_cast<int>(std::round(5.0 * scale)));
        const POINT pt{GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
        if (HitTestResizeBorder(parent, pt, edge, top_edge) != HTNOWHERE) {
          return HTTRANSPARENT;
        }
      }
    }
    return hit;
  }
  return ::DefSubclassProc(hwnd, message, wparam, lparam);
}

void FlutterWindow::OnDestroy() {
  pip_resize_active_ = false;
  pip_mode_active_ = false;
  if (child_view_hwnd_ != nullptr && ::IsWindow(child_view_hwnd_)) {
    ::RemoveWindowSubclass(child_view_hwnd_, ChildViewSubclassProc, 1);
  }
  child_view_hwnd_ = nullptr;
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
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
