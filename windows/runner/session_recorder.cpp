// فهمت — تطبيق سطح المكتب (ملف ٣ — §6.1/§6.2)
//
// حالة البند: خط الإنتاج الأصلي (Windows.Graphics.Capture للإطارات،
// Media Foundation H.264 للترميز، WASAPI loopback لصوت النظام، WASAPI capture
// للمايك، الخلط، وكتابة mp4 واحد) **مش متنفّذ في النسخة دي**. الملف بيسجّل
// القناة وبيرجّع حالة صريحة، عشان الواجهة تعرض «التسجيل غير متاح» (§8.4)
// بدل ما تعلّق أو تدّعي إن التسجيل شغال.
//
// ليه مش متنفّذ هنا:
//  1. ملف ٣ §6.1 بيقول التسجيل لازم ياخد من مسار الوسائط (الفريمات بعد فك
//     الترميز) مش من الشاشة، لأن النافذة مستثناة من التسجيل (WDA_EXCLUDEFROMCAPTURE).
//     ده محتاج خطّاف جوه المشغّل (mpv/libmpv) — قرار معماري لسه محتاج اتفاق.
//  2. بناء وتشغيل كود COM/Media Foundation محتاج جهاز ويندوز أو CI ويندوز
//     للتحقق، وده مش متاح في بيئة التنفيذ الحالية.
#include "session_recorder.h"

#include <flutter/encodable_value.h>
#include <flutter/event_channel.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <memory>
#include <string>

bool SessionRecorderPipelineAvailable() { return false; }

void RegisterSessionRecorderChannel(flutter::FlutterEngine* engine, HWND hwnd) {
  if (engine == nullptr) return;
  static std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel;
  static std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>> events;

  channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      engine->messenger(), "fahemt/session_recorder",
      &flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        if (call.method_name() == "pipeline") {
          flutter::EncodableMap info;
          info[flutter::EncodableValue("available")] = flutter::EncodableValue(false);
          info[flutter::EncodableValue("reason")] =
              flutter::EncodableValue("native-pipeline-not-implemented");
          info[flutter::EncodableValue("needs")] = flutter::EncodableValue(
              "Windows.Graphics.Capture + Media Foundation + WASAPI, وبناء/تحقق على ويندوز");
          result->Success(flutter::EncodableValue(info));
          return;
        }
        if (call.method_name() == "start") {
          // مفيش تسجيل شغال: الواجهة بتعرض تحذير §8.4 والجلسة بتكمل.
          result->Success(flutter::EncodableValue(false));
          return;
        }
        if (call.method_name() == "stop") {
          result->Success(flutter::EncodableValue());
          return;
        }
        result->NotImplemented();
      });

  // قناة الأحداث موجودة عشان الـDart يفضل متصل بيها، ومفيش أحداث من غير تسجيل.
  events = std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
      engine->messenger(), "fahemt/session_recorder/events",
      &flutter::StandardMethodCodec::GetInstance());
  events->SetStreamHandler(
      std::make_unique<flutter::StreamHandlerFunctions<flutter::EncodableValue>>(
          [](const flutter::EncodableValue* arguments,
             std::unique_ptr<flutter::EventSink<flutter::EncodableValue>>&& sink)
              -> std::unique_ptr<flutter::StreamHandlerError<flutter::EncodableValue>> {
            return nullptr;
          },
          [](const flutter::EncodableValue* arguments)
              -> std::unique_ptr<flutter::StreamHandlerError<flutter::EncodableValue>> {
            return nullptr;
          }));
}
