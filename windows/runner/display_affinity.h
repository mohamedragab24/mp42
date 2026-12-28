#ifndef RUNNER_DISPLAY_AFFINITY_H_
#define RUNNER_DISPLAY_AFFINITY_H_

#include <windows.h>

// §4.1: تتنفّذ بعد إنشاء نافذة المشغل، وبتتكرر مع كل نافذة مشغل جديدة.
// على نظام أقدم من 2004 الاستدعاء بيفشل والنافذة تظهر سوداء في التسجيل (خط ثاني مقبول).
bool ExcludeWindowFromCapture(HWND hwnd);

// إرجاع النافذة للتسجيل العادي بعد إغلاق المشغل/الـPDF.
bool RestoreWindowCapture(HWND hwnd);

#endif  // RUNNER_DISPLAY_AFFINITY_H_
