// فهمت — تطبيق سطح المكتب (ملف ٣ §4.1)
// استثناء نافذة المشغل من تسجيل الشاشة على ويندوز.
// WDA_EXCLUDEFROMCAPTURE = 0x00000011 — Windows 10 2004 (build 19041) وما بعده.
// على إصدار أقدم الاستدعاء بيرجع 0، وبنستخدم WDA_MONITOR (بيسمّن النافذة في التسجيل).
#include <windows.h>

#include "display_affinity.h"

namespace {
constexpr DWORD kWdaExcludeFromCapture = 0x00000011;
}  // namespace

bool ExcludeWindowFromCapture(HWND hwnd) {
  if (hwnd == nullptr) return false;
  if (SetWindowDisplayAffinity(hwnd, kWdaExcludeFromCapture) != 0) return true;
  // ويندوز أقدم من 2004: الخط الثاني المقبول — النافذة تظهر سوداء في التسجيل.
  return SetWindowDisplayAffinity(hwnd, WDA_MONITOR) != 0;
}

bool RestoreWindowCapture(HWND hwnd) {
  if (hwnd == nullptr) return false;
  return SetWindowDisplayAffinity(hwnd, WDA_NONE) != 0;
}
