#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <string>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  // GPU 兼容性兜底：某些老显卡/远程桌面/虚拟机上 Impeller(OpenGL ES) 会黑屏或白屏，
  // 设置环境变量 MPKG_DISABLE_IMPELLER=1 可退回 Skia 渲染。
  {
    wchar_t flag[8] = {0};
    if (::GetEnvironmentVariableW(L"MPKG_DISABLE_IMPELLER", flag, 8) > 0) {
      project.set_impeller_switch(flutter::ImpellerSwitch::Disabled);
    }
  }

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  // ── 单实例：已有实例在跑时，把命令行里的 .mpkg 转交给它（WM_COPYDATA），自己退出 ──
  HANDLE single_mutex =
      ::CreateMutexW(nullptr, TRUE, L"Local\\mpkg_unpacker_single_instance");
  if (single_mutex != nullptr && ::GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND existing = nullptr;
    for (int i = 0; i < 60 && existing == nullptr; ++i) {
      existing = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"mpkg Unpacker");
      if (existing == nullptr) ::Sleep(100);
    }
    if (existing != nullptr) {
      std::string target;
      for (const auto& arg : command_line_arguments) {
        if (arg.size() >= 5 && arg[0] != '-' &&
            _stricmp(arg.c_str() + arg.size() - 5, ".mpkg") == 0) {
          target = arg;
          break;
        }
      }
      if (!target.empty()) {
        COPYDATASTRUCT cds = {};
        cds.dwData = 0x4d504b47;  // 'MPKG'
        cds.cbData = static_cast<DWORD>(target.size() + 1);
        cds.lpData = const_cast<char*>(target.c_str());
        ::SendMessageW(existing, WM_COPYDATA, 0, reinterpret_cast<LPARAM>(&cds));
      }
      if (::IsIconic(existing)) {
        ::ShowWindow(existing, SW_RESTORE);
      } else {
        ::ShowWindow(existing, SW_SHOW);
      }
      ::SetForegroundWindow(existing);
    }
    if (single_mutex != nullptr) ::CloseHandle(single_mutex);
    ::CoUninitialize();
    return EXIT_SUCCESS;
  }

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"mpkg Unpacker", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
