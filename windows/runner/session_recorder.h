// فهمت — تطبيق سطح المكتب (ملف ٣ — §6.1/§6.2)
// قناة تسجيل الجلسة على ويندوز. العقد في lib/core/capture/session_recorder.dart:
//   MethodChannel  fahemt/session_recorder        (start / stop / pipeline)
//   EventChannel   fahemt/session_recorder/events (started / progress / failed)
#ifndef RUNNER_SESSION_RECORDER_H_
#define RUNNER_SESSION_RECORDER_H_

#include <flutter/flutter_engine.h>
#include <windows.h>

// بيسجّل قناة التسجيل على المحرّك. لازم يتنادى مرة واحدة بعد RegisterPlugins.
void RegisterSessionRecorderChannel(flutter::FlutterEngine* engine, HWND hwnd);

// هل خط الإنتاج الأصلي (Windows.Graphics.Capture + Media Foundation + WASAPI)
// مبني في النسخة دي؟ بيرجع false في البناء الحالي، و`pipeline` في القناة
// بيرجّع السبب بالتفصيل للـDart.
bool SessionRecorderPipelineAvailable();

#endif  // RUNNER_SESSION_RECORDER_H_
