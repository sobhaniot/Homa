#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>
#include <flutter/method_channel.h>
#include <flutter/encodable_value.h>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // تنظیمات پنجره و آیکون کنار ساعت، مستقل از داده‌های ماژول‌ها هستند.
  void SavePlacement();
  void RestorePlacement();
  bool AddTrayIcon();
  void ShowFromTray();
  void EnableStartup();
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> motion_channel_;
  bool tray_added_ = false;
  HWND tray_window_ = nullptr;
  UINT taskbar_created_ = 0;
  int initial_show_ = SW_SHOWNORMAL;
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
