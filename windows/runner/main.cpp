#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <stdlib.h>
#include <windows.h>

#include <string>
#include <vector>

#include "flutter_window.h"
#include "utils.h"
#include "app_branding.h"

namespace {

std::wstring PortableExeDirectory() {
  std::wstring buffer(MAX_PATH, L'\0');
  DWORD length = 0;
  for (;;) {
    length = ::GetModuleFileNameW(
        nullptr, buffer.data(), static_cast<DWORD>(buffer.size()));
    if (length == 0) {
      return std::wstring();
    }
    if (length < buffer.size() - 1) {
      buffer.resize(length);
      break;
    }
    buffer.resize(buffer.size() * 2);
  }
  const size_t slash = buffer.find_last_of(L"\\/");
  if (slash == std::wstring::npos) {
    return std::wstring();
  }
  return buffer.substr(0, slash);
}

std::wstring TrimWhitespace(const std::wstring& value) {
  const size_t start = value.find_first_not_of(L" \t\r\n");
  if (start == std::wstring::npos) {
    return std::wstring();
  }
  const size_t end = value.find_last_not_of(L" \t\r\n");
  return value.substr(start, end - start + 1);
}

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  const int size = ::MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
  if (size <= 0) return std::wstring();
  std::wstring out(static_cast<size_t>(size), L'\0');
  ::MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), out.data(), size);
  return out;
}

bool IsWindowsAbsolutePath(const std::wstring& path) {
  if (path.size() >= 2 && path[1] == L':') {
    return true;
  }
  return path.size() >= 2 &&
         ((path[0] == L'\\' && path[1] == L'\\') ||
          (path[0] == L'/' && path[1] == L'/'));
}

std::wstring CanonicalizeWindowsPath(const std::wstring& path) {
  const DWORD needed = ::GetFullPathNameW(path.c_str(), 0, nullptr, nullptr);
  if (needed == 0) return path;
  std::wstring full(static_cast<size_t>(needed), L'\0');
  const DWORD written =
      ::GetFullPathNameW(path.c_str(), needed, full.data(), nullptr);
  if (written == 0 || written >= needed) return path;
  full.resize(written);
  while (full.size() > 3 && (full.back() == L'\\' || full.back() == L'/')) {
    full.pop_back();
  }
  return full;
}

void EnsureDirectoryTree(const std::wstring& path) {
  if (path.empty()) return;
  for (size_t i = 0; i < path.size(); ++i) {
    if (path[i] == L'\\' || path[i] == L'/') {
      if (i == 2 && path[1] == L':') continue;
      if (i > 0) {
        const std::wstring prefix = path.substr(0, i);
        ::CreateDirectoryW(prefix.c_str(), nullptr);
      }
    }
  }
  ::CreateDirectoryW(path.c_str(), nullptr);
}

void ConfigurePortableEnvironment() {
  const std::wstring exe_dir = PortableExeDirectory();
  if (exe_dir.empty()) return;

  std::wstring configured = L".\\THLData";
  const std::wstring config_path = exe_dir + L"\\thl_portable_path.txt";
  const HANDLE handle = ::CreateFileW(
      config_path.c_str(), GENERIC_READ,
      FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr,
      OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (handle != INVALID_HANDLE_VALUE) {
    LARGE_INTEGER file_size{};
    if (::GetFileSizeEx(handle, &file_size) && file_size.QuadPart > 0 &&
        file_size.QuadPart <= 65536) {
      std::string raw(static_cast<size_t>(file_size.QuadPart), '\0');
      DWORD bytes_read = 0;
      if (::ReadFile(handle, raw.data(), static_cast<DWORD>(raw.size()),
                     &bytes_read, nullptr)) {
        raw.resize(bytes_read);
        if (raw.size() >= 3 && static_cast<unsigned char>(raw[0]) == 0xEF &&
            static_cast<unsigned char>(raw[1]) == 0xBB &&
            static_cast<unsigned char>(raw[2]) == 0xBF) {
          raw.erase(0, 3);
        }
        const std::wstring wide = TrimWhitespace(Utf8ToWide(raw));
        if (!wide.empty()) {
          configured = wide;
        }
      }
    }
    ::CloseHandle(handle);
  }

  for (wchar_t& ch : configured) {
    if (ch == L'/') ch = L'\\';
  }
  const std::wstring combined =
      IsWindowsAbsolutePath(configured)
          ? configured
          : (configured == L"." ? exe_dir : exe_dir + L"\\" + configured);
  const std::wstring portable_root = CanonicalizeWindowsPath(combined);
  const std::wstring webview_cache = portable_root + L"\\cache\\webview2";
  EnsureDirectoryTree(webview_cache);
  _wputenv_s(L"WEBVIEW2_USER_DATA_FOLDER", webview_cache.c_str());
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  ConfigurePortableEnvironment();
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(APP_WINDOW_TITLE, origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return static_cast<int>(msg.wParam);
}
