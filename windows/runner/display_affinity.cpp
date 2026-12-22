// فهمت — تطبيق سطح المكتب (ملف ٣ §4.1)
// استثناء نافذة المشغل من تسجيل الشاشة على ويندوز.
// WDA_EXCLUDEFROMCAPTURE = 0x00000011 — Windows 10 2004 (build 19041) وما بعده.
#include <windows.h>

#include "display_affinity.h"

bool ExcludeWindowFromCapture(HWND hwnd) {
  return SetWindowDisplayAffinity(hwnd, 0x00000011) != 0;
}
