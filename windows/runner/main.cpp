#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <delayimp.h>
#include <filesystem>

#include "flutter_window.h"
#include "utils.h"

static HMODULE selected_engine = nullptr;

// Bind the delayed Flutter imports to the selected module explicitly, even
// though another DLL with the same base name sits beside the executable.
static FARPROC WINAPI EngineImport(unsigned event, PDelayLoadInfo info) {
  if (event == dliNotePreLoadLibrary && selected_engine &&
      _stricmp(info->szDll, "flutter_windows.dll") == 0) {
    return reinterpret_cast<FARPROC>(selected_engine);
  }
  return nullptr;
}
extern "C" const PfnDliHook __pfnDliNotifyHook2 = EngineImport;

// Keep a single executable path for the Windows per-app GPU preference.
// Load only the four fixed paths in this kit, before any Flutter API call.
static bool SelectEngine(const std::vector<std::string>& args) {
  for (const auto& arg : args) {
    if (arg.rfind("--matrix=", 0) != 0) continue;
    if (arg.size() != 10 || arg.back() < 'A' || arg.back() > 'D') return false;
    wchar_t exe[32768]{};
    const DWORD n = GetModuleFileNameW(nullptr, exe, 32768);
    if (!n || n >= 32768 || GetModuleHandleW(L"flutter_windows.dll")) return false;
    auto root = std::filesystem::path(exe).parent_path();
    if (arg.back() != 'A') root /= std::filesystem::path(L"engines") /
        std::wstring(1, static_cast<wchar_t>(arg.back()));
    const auto dll = root / L"flutter_windows.dll";
    HMODULE engine = LoadLibraryExW(dll.c_str(), nullptr,
        LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32 |
        LOAD_LIBRARY_SEARCH_APPLICATION_DIR);
    if (!engine || engine != GetModuleHandleW(L"flutter_windows.dll")) return false;
    selected_engine = engine;
    return SUCCEEDED(__HrLoadAllImportsForDll("flutter_windows.dll"));
  }
  return true;
}

// Read the same raw counter that PresentMon writes with --qpc_time.
extern "C" __declspec(dllexport) long long MotionLabQpc() {
  LARGE_INTEGER value{};
  return QueryPerformanceCounter(&value) ? value.QuadPart : 0;
}

extern "C" __declspec(dllexport) long long MotionLabFrequency() {
  LARGE_INTEGER value{};
  return QueryPerformanceFrequency(&value) ? value.QuadPart : 0;
}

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

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();
  if (!SelectEngine(command_line_arguments)) return EXIT_FAILURE;
  flutter::DartProject project(L"data");

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"Flutter Motion Lab", origin, size)) {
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
