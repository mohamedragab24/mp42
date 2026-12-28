// فهمت — تطبيق سطح المكتب (ملف ٣ §4.1 / W-37)
#include "screen_protection_channel.h"

#include <flutter/encodable_value.h>
#include <flutter/flutter_engine.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <memory>

#include "display_affinity.h"

void RegisterScreenProtectionChannel(flutter::FlutterEngine* engine, HWND hwnd) {
  if (engine == nullptr) return;
  // الـchannel لازم يفضل عايش، والـmessenger بيحتفظ بالـhandler.
  static std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel;
  channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      engine->messenger(), "fahemt/screen_protection",
      &flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler(
      [hwnd](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        if (call.method_name() == "enable") {
          result->Success(flutter::EncodableValue(ExcludeWindowFromCapture(hwnd)));
        } else if (call.method_name() == "disable") {
          result->Success(flutter::EncodableValue(RestoreWindowCapture(hwnd)));
        } else {
          result->NotImplemented();
        }
      });
}
