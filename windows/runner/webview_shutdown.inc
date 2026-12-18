    valid_ = false;
    compositor_ = nullptr;
    graphics_context_ = nullptr;
    if (dispatcher_queue_controller_) {
      winrt::Windows::Foundation::IAsyncAction shutdown{nullptr};
      if (SUCCEEDED(dispatcher_queue_controller_->ShutdownQueueAsync(
              reinterpret_cast<ABI::Windows::Foundation::IAsyncAction**>(
                  winrt::put_abi(shutdown))))) {
        const ULONGLONG shutdown_deadline = ::GetTickCount64() + 500;
        bool quit_requested = false;
        int quit_code = 0;
        while (shutdown.Status() ==
                   winrt::Windows::Foundation::AsyncStatus::Started &&
               ::GetTickCount64() < shutdown_deadline) {
          MSG message{};
          if (PeekMessage(&message, nullptr, 0, 0, PM_REMOVE)) {
            if (message.message == WM_QUIT) {
              quit_requested = true;
              quit_code = static_cast<int>(message.wParam);
            } else {
              bool skip_flutter_dispatch = false;
              if (message.hwnd != nullptr) {
                wchar_t class_name[64] = {};
                if (::GetClassNameW(message.hwnd, class_name, 64) > 0) {
                  if (_wcsnicmp(class_name, L"Flutter", 7) == 0 ||
                      _wcsnicmp(class_name, L"FLUTTER", 7) == 0 ||
                      wcscmp(class_name, L"FFmpegKitFlutterEventWindow") == 0) {
                    skip_flutter_dispatch = true;
                  }
                }
              }
              if (!skip_flutter_dispatch) {
                TranslateMessage(&message);
                DispatchMessage(&message);
              }
            }
          } else {
            MsgWaitForMultipleObjectsEx(0, nullptr, 10, QS_ALLINPUT,
                                       MWMO_INPUTAVAILABLE);
          }
        }
        if (quit_requested) PostQuitMessage(quit_code);
      }
      dispatcher_queue_controller_ = nullptr;
    }
    rohelper_ = nullptr;
