#include "flutter_window.h"

#include <shellapi.h>
#include <dxgi.h>
#include <wrl/client.h>
#include <filesystem>
#include <optional>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"
#include "utils.h"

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
  using Value = flutter::EncodableValue;
  display_ = std::make_unique<flutter::MethodChannel<Value>>(
      flutter_controller_->engine()->messenger(), "motion_lab/display",
      &flutter::StandardMethodCodec::GetInstance());
  display_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "matrixDone") {
      result->Success();
      PostMessageW(GetHandle(), WM_CLOSE, 0, 0);
      return;
    }
    if (call.method_name() == "monitorStart") {
      Microsoft::WRL::ComPtr<IDXGIAdapter> adapter;
      DXGI_ADAPTER_DESC desc{};
      if (flutter_controller_->engine()->GetGraphicsAdapter(adapter.GetAddressOf()) &&
          adapter && SUCCEEDED(adapter->GetDesc(&desc))) {
        monitor_.Start(desc.AdapterLuid, desc.VendorId);
      }
      result->Success();
      return;
    }
    if (call.method_name() == "monitorStop") {
      result->Success(Value(monitor_.Stop()));
      return;
    }
    if (call.method_name() == "renderAdapter") {
      // Query Flutter's existing device. Enumerating adapters or creating a
      // second D3D device would not establish which one Flutter selected.
      Microsoft::WRL::ComPtr<IDXGIAdapter> adapter;
      DXGI_ADAPTER_DESC desc{};
      if (!flutter_controller_->engine()->GetGraphicsAdapter(
              adapter.GetAddressOf()) ||
          !adapter || FAILED(adapter->GetDesc(&desc))) {
        result->Success();
        return;
      }
      const auto name = Utf8FromUtf16(desc.Description);
      if (name.empty()) {
        result->Success();
        return;
      }
      result->Success(Value(flutter::EncodableMap{
          {Value("name"), Value(name)},
          {Value("vendor"), Value(static_cast<int64_t>(desc.VendorId))},
          {Value("device"), Value(static_cast<int64_t>(desc.DeviceId))},
          {Value("high"), Value(static_cast<int64_t>(desc.AdapterLuid.HighPart))},
          {Value("low"), Value(static_cast<int64_t>(desc.AdapterLuid.LowPart))},
      }));
      return;
    }
    if (call.method_name() == "openResults") {
      const auto* path = std::get_if<std::string>(call.arguments());
      if (path && !path->empty() && path->find('\0') == std::string::npos) {
        const auto folder = std::filesystem::u8path(*path);
        const DWORD attrs = GetFileAttributesW(folder.c_str());
        if (folder.is_absolute() && attrs != INVALID_FILE_ATTRIBUTES &&
            (attrs & FILE_ATTRIBUTE_DIRECTORY) != 0) {
          // Pass the directory as a Unicode shell target, never as command text.
          const auto opened = ShellExecuteW(GetHandle(), L"open", folder.c_str(),
                                            nullptr, nullptr, SW_SHOWNORMAL);
          if (reinterpret_cast<INT_PTR>(opened) > 32) {
            result->Success();
            return;
          }
        }
      }
      result->Error("open_failed", "Cannot open the saved directory.");
      return;
    }
    if (call.method_name() != "adapter") {
      result->NotImplemented();
      return;
    }
    MONITORINFOEXW info{};
    info.cbSize = sizeof(info);
    auto monitor = MonitorFromWindow(GetHandle(), MONITOR_DEFAULTTONEAREST);
    if (GetMonitorInfoW(monitor, &info)) {
      DISPLAY_DEVICEW device{};
      device.cb = sizeof(device);
      for (DWORD i = 0; EnumDisplayDevicesW(nullptr, i, &device, 0); ++i) {
        if (wcscmp(device.DeviceName, info.szDevice) == 0) {
          char model[512]{};
          if (WideCharToMultiByte(CP_UTF8, 0, device.DeviceString, -1, model,
                                  sizeof(model), nullptr, nullptr)) {
            result->Success(Value(std::string(model)));
            return;
          }
        }
      }
    }
    result->Success(Value("Unknown"));
  });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    ShowWindow(GetHandle(), SW_SHOWMAXIMIZED);
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  monitor_.Stop();
  display_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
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
