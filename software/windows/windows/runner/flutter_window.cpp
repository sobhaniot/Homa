#include "flutter_window.h"

#include <optional>
#include <shellapi.h>
#include <windowsx.h>
#include <algorithm>
// سربرگ GDI+ در حالت NOMINMAX به نام‌های استاندارد نیاز دارد.
using std::min;
using std::max;
#pragma warning(push)
#pragma warning(disable: 4458)
#include <gdiplus.h>
#pragma warning(pop)
#include <flutter/standard_method_codec.h>
#include "resource.h"

#include "flutter/generated_plugin_registrant.h"

namespace {
constexpr UINT kTrayMessage = WM_APP + 71;
constexpr UINT kTrayId = 1;
constexpr wchar_t kDesktopKey[] = L"Software\\Homa\\Desktop";
HWND motion_window = nullptr;
bool motion_red = false;
bool motion_sound = false;

// کتابخانهٔ رسم فقط یک بار در طول اجرای برنامه راه‌اندازی می‌شود.
struct MotionGraphics {
  ULONG_PTR token = 0;
  MotionGraphics() {
    Gdiplus::GdiplusStartupInput input;
    Gdiplus::GdiplusStartup(&token, &input, nullptr);
  }
  ~MotionGraphics() { if (token) Gdiplus::GdiplusShutdown(token); }
};

void PaintMotion(HDC dc, const RECT& rect) {
  static MotionGraphics graphics;
  if (!graphics.token) {
    FillRect(dc, &rect, static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH)));
    return;
  }
  Gdiplus::Graphics g(dc);
  g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
  g.Clear(Gdiplus::Color(255, 19, 34, 43));
  const float side = static_cast<float>(std::min(rect.right, rect.bottom));
  const float x = (rect.right - side) / 2.0f;
  const float y = (rect.bottom - side) / 2.0f;
  const float margin = std::max(4.0f, side * .11f);
  const float d = side - 2 * margin;
  if (d <= 2) return;
  // لبهٔ تیره، نور بالای چپ و انعکاس کوچک، حس گوی سه‌بعدی می‌سازند.
  Gdiplus::SolidBrush rim(Gdiplus::Color(255, 8, 19, 24));
  g.FillEllipse(&rim, x + margin - 2, y + margin - 2, d + 4, d + 4);
  Gdiplus::GraphicsPath sphere;
  sphere.AddEllipse(x + margin, y + margin, d, d);
  Gdiplus::PathGradientBrush shade(&sphere);
  shade.SetCenterPoint(Gdiplus::PointF(x + margin + d * .33f, y + margin + d * .27f));
  shade.SetCenterColor(motion_red ? Gdiplus::Color(255, 255, 132, 124)
                                 : Gdiplus::Color(255, 151, 255, 206));
  Gdiplus::Color edge = motion_red ? Gdiplus::Color(255, 135, 17, 35)
                                    : Gdiplus::Color(255, 0, 100, 72);
  INT count = 1;
  shade.SetSurroundColors(&edge, &count);
  g.FillPath(&shade, &sphere);
  Gdiplus::GraphicsPath highlight;
  highlight.AddEllipse(x + margin + d * .19f, y + margin + d * .13f, d * .34f, d * .20f);
  Gdiplus::PathGradientBrush gloss(&highlight);
  gloss.SetCenterColor(Gdiplus::Color(185, 255, 255, 255));
  Gdiplus::Color clear(0, 255, 255, 255);
  count = 1;
  gloss.SetSurroundColors(&clear, &count);
  g.FillPath(&gloss, &highlight);
}

LRESULT CALLBACK MotionWindowProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
  switch (msg) {
    case WM_NCCALCSIZE:
      if (wp) return 0;  // قاب نامرئی ویندوز برای تغییر اندازه حفظ می‌شود.
      break;
    case WM_NCHITTEST: {
      RECT r{}; GetWindowRect(hwnd, &r);
      const int x = GET_X_LPARAM(lp), y = GET_Y_LPARAM(lp);
      constexpr int edge = 6;
      const bool left = x < r.left + edge, right = x >= r.right - edge;
      const bool top = y < r.top + edge, bottom = y >= r.bottom - edge;
      if (top && left) return HTTOPLEFT;
      if (top && right) return HTTOPRIGHT;
      if (bottom && left) return HTBOTTOMLEFT;
      if (bottom && right) return HTBOTTOMRIGHT;
      if (left) return HTLEFT;
      if (right) return HTRIGHT;
      if (top) return HTTOP;
      if (bottom) return HTBOTTOM;
      return HTCAPTION;  // وسط برای جابه‌جایی و لبه‌ها برای تغییر اندازه‌اند.
    }
    case WM_GETMINMAXINFO: {
      auto* info = reinterpret_cast<MINMAXINFO*>(lp);
      info->ptMinTrackSize = {32, 32};
      info->ptMaxTrackSize = {320, 320};
      return 0;
    }
    case WM_SIZE: InvalidateRect(hwnd, nullptr, FALSE); return 0;
    case WM_EXITSIZEMOVE: {
      RECT r{}; GetWindowRect(hwnd, &r);
      RegSetKeyValueW(HKEY_CURRENT_USER, kDesktopKey, L"MotionBoundsV1", REG_BINARY, &r, sizeof(r));
      POINT p{r.left, r.top};
      RegSetKeyValueW(HKEY_CURRENT_USER, kDesktopKey, L"MotionPosition", REG_BINARY, &p, sizeof(p));
      return 0;
    }
    case WM_TIMER:
      if (motion_sound) MessageBeep(MB_ICONEXCLAMATION);
      return 0;
    case WM_PAINT: {
      PAINTSTRUCT ps{}; HDC dc = BeginPaint(hwnd, &ps);
      RECT r{}; GetClientRect(hwnd, &r);
      PaintMotion(dc, r);
      EndPaint(hwnd, &ps);
      return 0;
    }
  }
  return DefWindowProcW(hwnd, msg, wp, lp);
}

void UpdateMotionWindow(bool visible, bool red, bool sound) {
  if (!visible) {
    motion_sound = false;
    if (motion_window) { KillTimer(motion_window, 1); ShowWindow(motion_window, SW_HIDE); }
    return;
  }
  if (!motion_window) {
    WNDCLASSW cls{}; cls.lpfnWndProc = MotionWindowProc;
    cls.hInstance = GetModuleHandleW(nullptr); cls.lpszClassName = L"HomaMotionIndicator";
    RegisterClassW(&cls);
    POINT p{30, 30}; DWORD size = sizeof(p);
    RegGetValueW(HKEY_CURRENT_USER, kDesktopKey, L"MotionPosition", RRF_RT_REG_BINARY, nullptr, &p, &size);
    RECT r{p.x, p.y, p.x+40, p.y+40};
    RECT saved{}; size = sizeof(saved);
    if (RegGetValueW(HKEY_CURRENT_USER, kDesktopKey, L"MotionBoundsV1", RRF_RT_REG_BINARY,
                     nullptr, &saved, &size) == ERROR_SUCCESS && size == sizeof(saved)) {
      const LONG w = saved.right - saved.left, h = saved.bottom - saved.top;
      if (w >= 32 && w <= 320 && h >= 32 && h <= 320) {
        r = saved; p = {r.left, r.top};
      }
    }
    LONG width = r.right - r.left, height = r.bottom - r.top;
    MONITORINFO mi{sizeof(mi)};
    if (GetMonitorInfoW(MonitorFromRect(&r, MONITOR_DEFAULTTONEAREST), &mi)) {
      width = std::min(width, mi.rcWork.right - mi.rcWork.left);
      height = std::min(height, mi.rcWork.bottom - mi.rcWork.top);
      p.x = std::clamp(p.x, mi.rcWork.left, mi.rcWork.right-width);
      p.y = std::clamp(p.y, mi.rcWork.top, mi.rcWork.bottom-height);
    }
    motion_window = CreateWindowExW(WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE,
      cls.lpszClassName, L"هما | دزدگیر", WS_POPUP | WS_THICKFRAME, p.x, p.y, width, height,
      nullptr, nullptr, cls.hInstance, nullptr);
  }
  if (!motion_window) return;
  if (sound && !motion_sound) { MessageBeep(MB_ICONEXCLAMATION); SetTimer(motion_window, 1, 2000, nullptr); }
  if (!sound) KillTimer(motion_window, 1);
  const bool repaint = motion_red != red;
  motion_sound = sound; motion_red = red;
  ShowWindow(motion_window, SW_SHOWNOACTIVATE);
  if (repaint) InvalidateRect(motion_window, nullptr, FALSE);
}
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
  motion_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "homa/motion",
      &flutter::StandardMethodCodec::GetInstance());
  motion_channel_->SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() != "update") { result->NotImplemented(); return; }
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    auto flag = [args](const char* name) {
      if (!args) return false;
      auto it = args->find(flutter::EncodableValue(name));
      return it != args->end() && std::holds_alternative<bool>(it->second) && std::get<bool>(it->second);
    };
    UpdateMotionWindow(flag("visible"), flag("red"), flag("sound"));
    result->Success();
  });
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
  if (motion_window) { DestroyWindow(motion_window); motion_window = nullptr; }
  motion_channel_.reset();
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
