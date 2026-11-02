#include "flutter_window.h"

#include <optional>
#include <shellapi.h>
#include <algorithm>
#include "resource.h"

#include "flutter/generated_plugin_registrant.h"

namespace {
constexpr UINT kTrayMessage = WM_APP + 71;
constexpr UINT kTrayId = 1;
constexpr wchar_t kDesktopKey[] = L"Software\\Homa\\Desktop";
}

void FlutterWindow::SavePlacement() {
  WINDOWPLACEMENT placement{};
  placement.length = sizeof(placement);
  if (!GetWindowPlacement(GetHandle(), &placement)) return;
  // مینیمایز یا مخفی‌شدن نباید حالت عادی/بزرگ‌شدهٔ ذخیره‌شده را خراب کند.
  if (placement.showCmd == SW_SHOWMINIMIZED || placement.showCmd == SW_MINIMIZE) return;
  placement.showCmd = IsZoomed(GetHandle()) ? SW_SHOWMAXIMIZED : SW_SHOWNORMAL;
  RegSetKeyValueW(HKEY_CURRENT_USER, kDesktopKey, L"PlacementV1", REG_BINARY,
                 &placement, sizeof(placement));
}

void FlutterWindow::RestorePlacement() {
  WINDOWPLACEMENT placement{};
  DWORD bytes = sizeof(placement);
  if (RegGetValueW(HKEY_CURRENT_USER, kDesktopKey, L"PlacementV1", RRF_RT_REG_BINARY,
                   nullptr, &placement, &bytes) != ERROR_SUCCESS ||
      bytes != sizeof(placement) || placement.length != sizeof(placement)) return;
  RECT& rect = placement.rcNormalPosition;
  if (rect.right <= rect.left || rect.bottom <= rect.top) return;
  // اگر مانیتور قبلی جدا شده باشد، پنجره داخل نزدیک‌ترین نمایشگر باز می‌شود.
  MONITORINFO monitor{};
  monitor.cbSize = sizeof(monitor);
  if (GetMonitorInfoW(MonitorFromRect(&rect, MONITOR_DEFAULTTONEAREST), &monitor)) {
    const LONG width = std::min(rect.right - rect.left, monitor.rcWork.right - monitor.rcWork.left);
    const LONG height = std::min(rect.bottom - rect.top, monitor.rcWork.bottom - monitor.rcWork.top);
    rect.left = std::clamp(rect.left, monitor.rcWork.left, monitor.rcWork.right - width);
    rect.top = std::clamp(rect.top, monitor.rcWork.top, monitor.rcWork.bottom - height);
    rect.right = rect.left + width;
    rect.bottom = rect.top + height;
  }
  initial_show_ = placement.showCmd == SW_SHOWMAXIMIZED ? SW_SHOWMAXIMIZED : SW_SHOWNORMAL;
  placement.showCmd = SW_HIDE;
  SetWindowPlacement(GetHandle(), &placement);
}

bool FlutterWindow::AddTrayIcon() {
  NOTIFYICONDATAW icon{};
  icon.cbSize = sizeof(icon);
  icon.hWnd = GetHandle();
  icon.uID = kTrayId;
  icon.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  icon.uCallbackMessage = kTrayMessage;
  icon.hIcon = LoadIconW(GetModuleHandle(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON));
  wcscpy_s(icon.szTip, L"Homa — هما");
  tray_added_ = Shell_NotifyIconW(NIM_ADD, &icon) != FALSE;
  tray_window_ = icon.hWnd;
  if (tray_added_) {
    icon.uVersion = NOTIFYICON_VERSION_4;
    Shell_NotifyIconW(NIM_SETVERSION, &icon);
  }
  return tray_added_;
}

void FlutterWindow::ShowFromTray() {
  ShowWindow(GetHandle(), IsIconic(GetHandle()) ? SW_RESTORE : SW_SHOW);
  SetForegroundWindow(GetHandle());
}

void FlutterWindow::EnableStartup() {
  wchar_t path[32768]{};
  const DWORD length = GetModuleFileNameW(nullptr, path, 32768);
  if (!length || length >= 32768) return;
  const std::wstring command = L"\"" + std::wstring(path) + L"\"";
  RegSetKeyValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Run",
                 L"HomaControl", REG_SZ, command.c_str(), static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t)));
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
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  RestorePlacement();
  taskbar_created_ = RegisterWindowMessageW(L"TaskbarCreated");
  AddTrayIcon();
  EnableStartup();

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    ShowWindow(GetHandle(), initial_show_);
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (tray_added_) {
    NOTIFYICONDATAW icon{};
    icon.cbSize = sizeof(icon);
    icon.hWnd = tray_window_;
    icon.uID = kTrayId;
    Shell_NotifyIconW(NIM_DELETE, &icon);
    tray_added_ = false;
  }
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (taskbar_created_ && message == taskbar_created_) {
    AddTrayIcon();
    return 0;
  }
  if (message == WM_CLOSE || message == WM_EXITSIZEMOVE ||
      (message == WM_SYSCOMMAND && (wparam & 0xfff0) == SC_MINIMIZE)) SavePlacement();
  if (message == WM_SIZE && wparam == SIZE_MINIMIZED && tray_added_) {
    ShowWindow(hwnd, SW_HIDE);
    return 0;
  }
  if (message == kTrayMessage) {
    const UINT event = LOWORD(lparam);
    if (event == NIN_SELECT || event == NIN_KEYSELECT || event == WM_LBUTTONUP) {
      ShowFromTray();
    } else if (event == WM_CONTEXTMENU || event == WM_RBUTTONUP) {
      POINT point{};
      GetCursorPos(&point);
      HMENU menu = CreatePopupMenu();
      AppendMenuW(menu, MF_STRING, 1, L"باز کردن هما");
      AppendMenuW(menu, MF_STRING, 2, L"خروج");
      SetForegroundWindow(hwnd);
      const UINT selected = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON,
                                           point.x, point.y, 0, hwnd, nullptr);
      DestroyMenu(menu);
      if (selected == 1) ShowFromTray();
      if (selected == 2) PostMessageW(hwnd, WM_CLOSE, 0, 0);
    }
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
