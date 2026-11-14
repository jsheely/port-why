#include "window_placement.h"

#include <algorithm>
#include <cstdint>

namespace {

constexpr const wchar_t kKey[] = L"Software\\net.thirtytech\\Port Why";
constexpr const wchar_t kValue[] = L"WindowPlacement";

// Bumped whenever Stored changes shape, so an old one is ignored.
constexpr int32_t kVersion = 1;

struct Stored {
  int32_t version;
  int32_t left;
  int32_t top;
  int32_t right;
  int32_t bottom;
  int32_t maximized;
};

// How much of the top of the window must be on a monitor's work area for it
// to be found and dragged: the height of the title bar the app draws, and
// enough of its width to take hold of, in physical pixels.
constexpr LONG kGrabHeight = 40;
constexpr LONG kGrabWidth = 120;

// GetWindowPlacement and SetWindowPlacement measure from the corner of the
// primary monitor's work area rather than of the screen; this is how far
// apart the two are.
POINT WorkspaceOffset() {
  MONITORINFO info = {sizeof(info)};
  GetMonitorInfo(MonitorFromPoint({0, 0}, MONITOR_DEFAULTTOPRIMARY), &info);
  return {info.rcWork.left - info.rcMonitor.left,
          info.rcWork.top - info.rcMonitor.top};
}

}  // namespace

void SaveWindowPlacement(HWND window) {
  WINDOWPLACEMENT placement = {sizeof(placement)};
  if (!GetWindowPlacement(window, &placement)) {
    return;
  }
  const POINT offset = WorkspaceOffset();
  const RECT& normal = placement.rcNormalPosition;
  const bool maximized =
      placement.showCmd == SW_SHOWMAXIMIZED ||
      (placement.showCmd == SW_SHOWMINIMIZED &&
       (placement.flags & WPF_RESTORETOMAXIMIZED) != 0);
  const Stored stored = {kVersion,
                         normal.left + offset.x,
                         normal.top + offset.y,
                         normal.right + offset.x,
                         normal.bottom + offset.y,
                         maximized ? 1 : 0};
  RegSetKeyValue(HKEY_CURRENT_USER, kKey, kValue, REG_BINARY, &stored,
                 sizeof(stored));
}

std::optional<SavedPlacement> LoadWindowPlacement() {
  Stored stored = {};
  DWORD size = sizeof(stored);
  if (RegGetValue(HKEY_CURRENT_USER, kKey, kValue, RRF_RT_REG_BINARY, nullptr,
                  &stored, &size) != ERROR_SUCCESS ||
      size != sizeof(stored) || stored.version != kVersion) {
    return std::nullopt;
  }
  const RECT bounds = {stored.left, stored.top, stored.right, stored.bottom};
  const LONG width = bounds.right - bounds.left;
  const LONG height = bounds.bottom - bounds.top;
  if (width <= 0 || height <= 0) {
    return std::nullopt;
  }

  // The monitor it was on may be gone, or smaller now.
  HMONITOR monitor = MonitorFromRect(&bounds, MONITOR_DEFAULTTONULL);
  if (!monitor) {
    return std::nullopt;
  }
  MONITORINFO info = {sizeof(info)};
  if (!GetMonitorInfo(monitor, &info)) {
    return std::nullopt;
  }
  const RECT& work = info.rcWork;
  if (width > work.right - work.left || height > work.bottom - work.top) {
    return std::nullopt;
  }
  const LONG grab_width =
      std::min(bounds.right, work.right) - std::max(bounds.left, work.left);
  const LONG grab_top = std::max(bounds.top, work.top);
  const LONG grab_bottom = std::min(bounds.top + kGrabHeight, work.bottom);
  if (grab_width < std::min(kGrabWidth, width) ||
      grab_bottom - grab_top < kGrabHeight / 2) {
    return std::nullopt;
  }

  return SavedPlacement{bounds, stored.maximized != 0};
}
