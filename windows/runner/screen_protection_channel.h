#ifndef RUNNER_SCREEN_PROTECTION_CHANNEL_H_
#define RUNNER_SCREEN_PROTECTION_CHANNEL_H_

#include <windows.h>

namespace flutter {
class FlutterEngine;
}  // namespace flutter

// W-37: قناة fahemt/screen_protection — بتمنع تصوير/تسجيل شاشة نافذة التطبيق
// (SetWindowDisplayAffinity بوضع WDA_EXCLUDEFROMCAPTURE).
// بتتسجّل من flutter_window.cpp بعد RegisterPlugins.
void RegisterScreenProtectionChannel(flutter::FlutterEngine* engine, HWND hwnd);

#endif  // RUNNER_SCREEN_PROTECTION_CHANNEL_H_
