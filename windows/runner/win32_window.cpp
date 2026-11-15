#include "win32_window.h"

#include <dwmapi.h>
#include <flutter_windows.h>
#include <windowsx.h>

#include "resource.h"
#include "window_placement.h"

namespace {

/// Window attribute that enables dark mode window decorations.
///
/// Redefined in case the developer's machine has a Windows SDK older than
/// version 10.0.22000.0.
/// See: https://docs.microsoft.com/windows/win32/api/dwmapi/ne-dwmapi-dwmwindowattribute
#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif

/// Window attribute that colours the frame. Windows 11 only; redefined for
/// the same reason as above.
#ifndef DWMWA_BORDER_COLOR
#define DWMWA_BORDER_COLOR 34
#endif

constexpr const wchar_t kWindowClassName[] = L"FLUTTER_RUNNER_WIN32_WINDOW";

/// A dim edge to frame the app's backdrop.
constexpr COLORREF kBorderColor = RGB(0x1b, 0x2a, 0x4a);

/// The app draws its own title bar across the top of the client area. These
/// are its height and the width of the buttons at its right-hand end, in
/// logical pixels, and must match TitleBar in lib/src/ui/title_bar.dart.
constexpr int kTitleBarHeight = 52;
constexpr int kWindowButtonsWidth = 138;

/// How much of the top edge resizes the window rather than belonging to the
/// title bar, and how far along it the corners reach.
constexpr int kResizeStrip = 5;
constexpr int kResizeCorner = 16;

/// The Flutter view's own window procedure, which ContentProc stands in for.
static WNDPROC g_content_proc = nullptr;

/// What in the title bar is clicked rather than dragged, as the app last
/// reported it: left, top, right and bottom of each, in logical pixels. Until
/// it has, that is taken to be the buttons alone.
static std::vector<double> g_title_bar_controls;
static bool g_title_bar_controls_known = false;

// The number of Win32Window objects that currently exist.
static int g_active_window_count = 0;

using EnableNonClientDpiScaling = BOOL __stdcall(HWND hwnd);

// Scale helper to convert logical scaler values to physical using passed in
// scale factor
int Scale(int source, double scale_factor) {
  return static_cast<int>(source * scale_factor);
}

// Dynamically loads the |EnableNonClientDpiScaling| from the User32 module.
// This API is only needed for PerMonitor V1 awareness mode.
void EnableFullDpiSupportIfAvailable(HWND hwnd) {
  HMODULE user32_module = LoadLibraryA("User32.dll");
  if (!user32_module) {
    return;
  }
  auto enable_non_client_dpi_scaling =
      reinterpret_cast<EnableNonClientDpiScaling*>(
          GetProcAddress(user32_module, "EnableNonClientDpiScaling"));
  if (enable_non_client_dpi_scaling != nullptr) {
    enable_non_client_dpi_scaling(hwnd);
  }
  FreeLibrary(user32_module);
}

// Which part of the frame the app draws itself is at |lparam|, a point on
// screen as WM_NCHITTEST gives it: HTCLIENT where the point is Flutter's.
LRESULT HitTestFrame(HWND window, LPARAM lparam) {
  POINT point = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
  ScreenToClient(window, &point);
  RECT client;
  GetClientRect(window, &client);
  double scale_factor = GetDpiForWindow(window) / 96.0;

  // A maximized window has no edge to drag.
  if (!IsZoomed(window) && point.y < Scale(kResizeStrip, scale_factor)) {
    int corner = Scale(kResizeCorner, scale_factor);
    if (point.x < corner) {
      return HTTOPLEFT;
    }
    if (point.x >= client.right - corner) {
      return HTTOPRIGHT;
    }
    return HTTOP;
  }
  if (point.y >= Scale(kTitleBarHeight, scale_factor)) {
    return HTCLIENT;
  }
  if (!g_title_bar_controls_known) {
    return point.x < client.right - Scale(kWindowButtonsWidth, scale_factor)
               ? HTCAPTION
               : HTCLIENT;
  }
  double x = point.x / scale_factor;
  double y = point.y / scale_factor;
  const std::vector<double>& edges = g_title_bar_controls;
  for (size_t i = 0; i + 3 < edges.size(); i += 4) {
    if (x >= edges[i] && y >= edges[i + 1] && x < edges[i + 2] &&
        y < edges[i + 3]) {
      return HTCLIENT;
    }
  }
  return HTCAPTION;
}

// Window procedure for the Flutter view. The view covers the whole client
// area, so it has to step aside wherever the frame is for Windows to ask the
// top level window about it instead.
LRESULT CALLBACK ContentProc(HWND content,
                             UINT message,
                             WPARAM wparam,
                             LPARAM lparam) noexcept {
  if (message == WM_NCHITTEST &&
      HitTestFrame(GetAncestor(content, GA_PARENT), lparam) != HTCLIENT) {
    return HTTRANSPARENT;
  }
  return CallWindowProc(g_content_proc, content, message, wparam, lparam);
}

}  // namespace

// Manages the Win32Window's window class registration.
class WindowClassRegistrar {
 public:
  ~WindowClassRegistrar() = default;

  // Returns the singleton registrar instance.
  static WindowClassRegistrar* GetInstance() {
    if (!instance_) {
      instance_ = new WindowClassRegistrar();
    }
    return instance_;
  }

  // Returns the name of the window class, registering the class if it hasn't
  // previously been registered.
  const wchar_t* GetWindowClass();

  // Unregisters the window class. Should only be called if there are no
  // instances of the window.
  void UnregisterWindowClass();

 private:
  WindowClassRegistrar() = default;

  static WindowClassRegistrar* instance_;

  bool class_registered_ = false;
};

WindowClassRegistrar* WindowClassRegistrar::instance_ = nullptr;

const wchar_t* WindowClassRegistrar::GetWindowClass() {
  if (!class_registered_) {
    WNDCLASS window_class{};
    window_class.hCursor = LoadCursor(nullptr, IDC_ARROW);
    window_class.lpszClassName = kWindowClassName;
    window_class.style = CS_HREDRAW | CS_VREDRAW;
    window_class.cbClsExtra = 0;
    window_class.cbWndExtra = 0;
    window_class.hInstance = GetModuleHandle(nullptr);
    window_class.hIcon =
        LoadIcon(window_class.hInstance, MAKEINTRESOURCE(IDI_APP_ICON));
    window_class.hbrBackground = 0;
    window_class.lpszMenuName = nullptr;
    window_class.lpfnWndProc = Win32Window::WndProc;
    RegisterClass(&window_class);
    class_registered_ = true;
  }
  return kWindowClassName;
}

void WindowClassRegistrar::UnregisterWindowClass() {
  UnregisterClass(kWindowClassName, nullptr);
  class_registered_ = false;
}

Win32Window::Win32Window() {
  ++g_active_window_count;
}

Win32Window::~Win32Window() {
  --g_active_window_count;
  Destroy();
}

bool Win32Window::Create(const std::wstring& title,
                         const Point& origin,
                         const Size& size) {
  Destroy();

  const wchar_t* window_class =
      WindowClassRegistrar::GetInstance()->GetWindowClass();

  // Open where the window was last closed, if that is still on screen;
  // otherwise at |origin| and |size| on the default monitor. The saved
  // bounds are already in physical pixels on the monitor they belong to, so
  // creating the window there gives it that monitor's scale from the start.
  std::optional<SavedPlacement> saved = LoadWindowPlacement();
  int x, y, width, height;
  if (saved) {
    x = saved->bounds.left;
    y = saved->bounds.top;
    width = saved->bounds.right - saved->bounds.left;
    height = saved->bounds.bottom - saved->bounds.top;
    show_maximized_ = saved->maximized;
  } else {
    const POINT target_point = {static_cast<LONG>(origin.x),
                                static_cast<LONG>(origin.y)};
    HMONITOR monitor =
        MonitorFromPoint(target_point, MONITOR_DEFAULTTONEAREST);
    UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
    double scale_factor = dpi / 96.0;
    x = Scale(origin.x, scale_factor);
    y = Scale(origin.y, scale_factor);
    width = Scale(size.width, scale_factor);
    height = Scale(size.height, scale_factor);
  }

  HWND window = CreateWindow(window_class, title.c_str(), WS_OVERLAPPEDWINDOW,
                             x, y, width, height, nullptr, nullptr,
                             GetModuleHandle(nullptr), this);

  if (!window) {
    return false;
  }

  UpdateTheme(window);

  return OnCreate();
}

bool Win32Window::Show() {
  return ShowWindow(window_handle_,
                    show_maximized_ ? SW_SHOWMAXIMIZED : SW_SHOWNORMAL);
}

// static
LRESULT CALLBACK Win32Window::WndProc(HWND const window,
                                      UINT const message,
                                      WPARAM const wparam,
                                      LPARAM const lparam) noexcept {
  if (message == WM_NCCREATE) {
    auto window_struct = reinterpret_cast<CREATESTRUCT*>(lparam);
    SetWindowLongPtr(window, GWLP_USERDATA,
                     reinterpret_cast<LONG_PTR>(window_struct->lpCreateParams));

    auto that = static_cast<Win32Window*>(window_struct->lpCreateParams);
    EnableFullDpiSupportIfAvailable(window);
    that->window_handle_ = window;
  } else if (Win32Window* that = GetThisFromHandle(window)) {
    return that->MessageHandler(window, message, wparam, lparam);
  }

  return DefWindowProc(window, message, wparam, lparam);
}

LRESULT
Win32Window::MessageHandler(HWND hwnd,
                            UINT const message,
                            WPARAM const wparam,
                            LPARAM const lparam) noexcept {
  switch (message) {
    case WM_ENDSESSION:
      // Signing out or shutting down ends the app without destroying the
      // window.
      if (wparam) {
        SaveWindowPlacement(hwnd);
      }
      return 0;

    // The placement is saved whenever it settles, not just on close, so it
    // survives the app ending without its window being destroyed: stopped
    // from the debugger or Task Manager, or crashing.
    case WM_ENTERSIZEMOVE:
      in_size_move_ = true;
      break;

    case WM_EXITSIZEMOVE:
      in_size_move_ = false;
      SaveWindowPlacement(hwnd);
      break;

    case WM_WINDOWPOSCHANGED: {
      // Maximizing, restoring, snapping and Win+arrows move the window
      // without a drag. Until it is shown it is still where it opened.
      const auto* pos = reinterpret_cast<const WINDOWPOS*>(lparam);
      if (!in_size_move_ && IsWindowVisible(hwnd) &&
          (pos->flags & (SWP_NOMOVE | SWP_NOSIZE)) !=
              (SWP_NOMOVE | SWP_NOSIZE)) {
        SaveWindowPlacement(hwnd);
      }
      break;  // DefWindowProc turns it into WM_SIZE and WM_MOVE.
    }

    case WM_DESTROY:
      SaveWindowPlacement(hwnd);
      window_handle_ = nullptr;
      Destroy();
      if (quit_on_close_) {
        PostQuitMessage(0);
      }
      return 0;

    case WM_DPICHANGED: {
      auto newRectSize = reinterpret_cast<RECT*>(lparam);
      LONG newWidth = newRectSize->right - newRectSize->left;
      LONG newHeight = newRectSize->bottom - newRectSize->top;

      SetWindowPos(hwnd, nullptr, newRectSize->left, newRectSize->top, newWidth,
                   newHeight, SWP_NOZORDER | SWP_NOACTIVATE);

      return 0;
    }
    case WM_GETMINMAXINFO: {
      // Down to a single column of cards. Any narrower and the title bar's
      // switches no longer fit beside the window's buttons.
      auto info = reinterpret_cast<MINMAXINFO*>(lparam);
      double scale_factor = GetDpiForWindow(hwnd) / 96.0;
      info->ptMinTrackSize.x = Scale(440, scale_factor);
      info->ptMinTrackSize.y = Scale(420, scale_factor);
      return 0;
    }

    case WM_NCCALCSIZE: {
      // Keep the borders Windows resizes by, but give the title bar's room
      // to the client area. |lparam| starts with the window's rectangle
      // whatever |wparam| is.
      auto rect = reinterpret_cast<RECT*>(lparam);
      const RECT window = *rect;
      DefWindowProc(hwnd, message, wparam, lparam);
      // A maximized window hangs off the screen by a border all round.
      rect->top =
          IsZoomed(hwnd) ? window.top + (rect->left - window.left) : window.top;
      return 0;
    }

    case WM_NCHITTEST: {
      LRESULT hit = DefWindowProc(hwnd, message, wparam, lparam);
      return hit == HTCLIENT ? HitTestFrame(hwnd, lparam) : hit;
    }

    case WM_SIZE: {
      RECT rect = GetClientArea();
      if (child_content_ != nullptr) {
        // Size and position the child window.
        MoveWindow(child_content_, rect.left, rect.top, rect.right - rect.left,
                   rect.bottom - rect.top, TRUE);
      }
      return 0;
    }

    case WM_ACTIVATE:
      if (child_content_ != nullptr) {
        SetFocus(child_content_);
      }
      return 0;

    case WM_DWMCOLORIZATIONCOLORCHANGED:
      UpdateTheme(hwnd);
      return 0;
  }

  return DefWindowProc(window_handle_, message, wparam, lparam);
}

void Win32Window::Destroy() {
  OnDestroy();

  if (window_handle_) {
    DestroyWindow(window_handle_);
    window_handle_ = nullptr;
  }
  if (g_active_window_count == 0) {
    WindowClassRegistrar::GetInstance()->UnregisterWindowClass();
  }
}

Win32Window* Win32Window::GetThisFromHandle(HWND const window) noexcept {
  return reinterpret_cast<Win32Window*>(
      GetWindowLongPtr(window, GWLP_USERDATA));
}

void Win32Window::SetChildContent(HWND content) {
  child_content_ = content;
  SetParent(content, window_handle_);
  g_content_proc = reinterpret_cast<WNDPROC>(SetWindowLongPtr(
      content, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(ContentProc)));
  RECT frame = GetClientArea();

  MoveWindow(content, frame.left, frame.top, frame.right - frame.left,
             frame.bottom - frame.top, true);

  SetFocus(child_content_);
}

RECT Win32Window::GetClientArea() {
  RECT frame;
  GetClientRect(window_handle_, &frame);
  return frame;
}

HWND Win32Window::GetHandle() {
  return window_handle_;
}

void Win32Window::SetQuitOnClose(bool quit_on_close) {
  quit_on_close_ = quit_on_close;
}

void Win32Window::SetTitleBarControls(const std::vector<double>& edges) {
  g_title_bar_controls = edges;
  g_title_bar_controls_known = true;
}

bool Win32Window::OnCreate() {
  // No-op; provided for subclasses.
  return true;
}

void Win32Window::OnDestroy() {
  // No-op; provided for subclasses.
}

void Win32Window::UpdateTheme(HWND const window) {
  // The app is dark whatever the system theme is, so its frame is too.
  BOOL enable_dark_mode = TRUE;
  DwmSetWindowAttribute(window, DWMWA_USE_IMMERSIVE_DARK_MODE,
                        &enable_dark_mode, sizeof(enable_dark_mode));
  // Before Windows 11 this fails, leaving the stock dark frame.
  DwmSetWindowAttribute(window, DWMWA_BORDER_COLOR, &kBorderColor,
                        sizeof(kBorderColor));
}
