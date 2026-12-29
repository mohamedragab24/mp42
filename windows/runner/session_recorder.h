// فهمت — تطبيق سطح المكتب (ملف ٣ — §6.1/§6.2)
// تسجيل الجلسة على ويندوز: التقاط الشاشة (GDI) + صوت النظام (WASAPI loopback)
// + المايك + خلط + ترميز H.264/AAC + كتابة mp4 واحدة (Media Foundation).
#ifndef RUNNER_SESSION_RECORDER_H_
#define RUNNER_SESSION_RECORDER_H_

#include <flutter/flutter_engine.h>
#include <windows.h>

// بيسجّل قناة التسجيل (fahemt/session_recorder) على المحرّك.
void RegisterSessionRecorderChannel(flutter::FlutterEngine* engine, HWND hwnd);

// هل خط الإنتاج متاح على النسخة دي؟ (ويندوز ٨+ مع Media Foundation)
bool SessionRecorderPipelineAvailable();

#endif  // RUNNER_SESSION_RECORDER_H_
