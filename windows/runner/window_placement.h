#ifndef RUNNER_WINDOW_PLACEMENT_H_
#define RUNNER_WINDOW_PLACEMENT_H_

#include <windows.h>

#include <optional>

// Where the window was when it last closed: its bounds when neither
// maximized nor minimized, in physical pixels on screen, and whether it was
// maximized.
struct SavedPlacement {
  RECT bounds;
  bool maximized;
};

// Remembers where |window| is, to open there next time.
void SaveWindowPlacement(HWND window);

// Where the window was when it last closed, if that is still on a monitor
// that is connected now and big enough to hold it.
std::optional<SavedPlacement> LoadWindowPlacement();

#endif  // RUNNER_WINDOW_PLACEMENT_H_
