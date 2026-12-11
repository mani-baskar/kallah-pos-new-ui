#include "flutter_window.h"

#include <optional>
#include <cstdint>
#include <dwmapi.h>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"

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

  // The native Windows 11 caption sits above Flutter's own themed AppBar.
  // Use DWM colours to keep that system caption in sync with the app palette.
  title_bar_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "kallah/window_theme",
          &flutter::StandardMethodCodec::GetInstance());
  title_bar_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() != "setTitleBarColors") {
          result->NotImplemented();
          return;
        }
        const auto* arguments =
            std::get_if<flutter::EncodableMap>(call.arguments());
        if (arguments == nullptr) {
          result->Error("invalid_args", "Expected a color map");
          return;
        }
        const auto bg =
            arguments->find(flutter::EncodableValue("background"));
        const auto fg =
            arguments->find(flutter::EncodableValue("foreground"));
        if (bg == arguments->end() || fg == arguments->end()) {
          result->Error("invalid_args", "Missing caption colors");
          return;
        }
        const auto* background = std::get_if<int32_t>(&bg->second);
        const auto* foreground = std::get_if<int32_t>(&fg->second);
        if (background == nullptr || foreground == nullptr) {
          result->Error("invalid_args", "Caption colors must be integers");
          return;
        }
        const auto to_colorref = [](uint32_t rgb) -> COLORREF {
          return RGB((rgb >> 16) & 0xFF, (rgb >> 8) & 0xFF, rgb & 0xFF);
        };
        const COLORREF caption =
            to_colorref(static_cast<uint32_t>(*background));
        const COLORREF text =
            to_colorref(static_cast<uint32_t>(*foreground));
        const HWND hwnd = GetHandle();
        if (hwnd == nullptr) {
          result->Success(flutter::EncodableValue(false));
          return;
        }

        // 35 = DWMWA_CAPTION_COLOR, 36 = DWMWA_TEXT_COLOR.
        // These attributes are available on Windows 11 build 22000+.
        // Older Windows releases return failure and keep system decoration.
        const HRESULT caption_result = DwmSetWindowAttribute(
            hwnd, static_cast<DWMWINDOWATTRIBUTE>(35), &caption,
            sizeof(caption));
        const HRESULT text_result = DwmSetWindowAttribute(
            hwnd, static_cast<DWMWINDOWATTRIBUTE>(36), &text,
            sizeof(text));
        result->Success(flutter::EncodableValue(
            SUCCEEDED(caption_result) && SUCCEEDED(text_result)));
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

void FlutterWindow::OnDestroy() {
  title_bar_channel_.reset();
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
