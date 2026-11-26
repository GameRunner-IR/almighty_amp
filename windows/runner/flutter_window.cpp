#include "flutter_window.h"

#include <optional>

#include <flutter/method_result_functions.h>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"

namespace {

constexpr UINT kFinishCloseMessage = WM_APP + 1;
constexpr UINT_PTR kCloseTimerId = 1;
constexpr UINT kCloseTimeoutMilliseconds = 2000;
constexpr char kWindowCloseChannel[] = "almighty_amp/window_close";
constexpr char kRequestCloseMethod[] = "requestClose";

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {
  if (close_alive_) *close_alive_ = false;
}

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
  close_alive_ = std::make_shared<bool>(true);
  close_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), kWindowCloseChannel,
          &flutter::StandardMethodCodec::GetInstance());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  return true;
}

void FlutterWindow::OnDestroy() {
  if (close_alive_) *close_alive_ = false;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }
  close_channel_.reset();

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Intercept the title-bar close (and Alt+F4 / taskbar close) before Flutter
  // or the default window procedure can tear the process down. Returning here
  // leaves the window alive until BLE cleanup completes or times out.
  if (message == WM_CLOSE) {
    RequestClose();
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
    case kFinishCloseMessage:
      FinishClose();
      return 0;

    case WM_TIMER:
      if (wparam == kCloseTimerId) {
        FinishClose();
        return 0;
      }
      break;

    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}

void FlutterWindow::RequestClose() {
  if (close_requested_) {
    return;
  }
  close_requested_ = true;

  HWND hwnd = GetHandle();
  if (!close_channel_ || !hwnd) {
    PostFinishClose();
    return;
  }

  auto alive = close_alive_;
  auto complete = [alive, this](const flutter::EncodableValue*) {
    if (alive && *alive) {
      PostMessageW(GetHandle(), kFinishCloseMessage, 0, 0);
    }
  };
  auto failed = [alive, this](const std::string&, const std::string&,
                              const flutter::EncodableValue*) {
    if (alive && *alive) {
      PostMessageW(GetHandle(), kFinishCloseMessage, 0, 0);
    }
  };
  auto not_implemented = [alive, this]() {
    if (alive && *alive) {
      PostMessageW(GetHandle(), kFinishCloseMessage, 0, 0);
    }
  };

  close_channel_->InvokeMethod(
      kRequestCloseMethod, nullptr,
      std::make_unique<flutter::MethodResultFunctions<
          flutter::EncodableValue>>(complete, failed, not_implemented));

  // Fallback for the case where Dart never replies (for example, if the close
  // request arrives before the method-channel handler is registered).
  SetTimer(hwnd, kCloseTimerId, kCloseTimeoutMilliseconds, nullptr);
}

void FlutterWindow::PostFinishClose() {
  if (HWND hwnd = GetHandle()) {
    PostMessageW(hwnd, kFinishCloseMessage, 0, 0);
  }
}

void FlutterWindow::FinishClose() {
  if (close_finished_) {
    return;
  }
  close_finished_ = true;

  HWND hwnd = GetHandle();
  if (!hwnd) {
    return;
  }
  KillTimer(hwnd, kCloseTimerId);
  DestroyWindow(hwnd);
}
