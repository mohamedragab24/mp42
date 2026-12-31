# ملاحظات فرع سطح المكتب (feat/windows-desktop)

الفرع ده مبني على `dev48` — نفس كود التطبيق اللي بيتنشر منه الأندرويد (package `com.fahemt`) — ومش مبني على `main` بتاع الفورك، لأن الفرع ده تاريخه قديم وبيقود لتطبيق تاني خالص.

## ١. إصدارات Firebase مختلفة عن فرع الأندرويد

| الحزمة | فرع سطح المكتب (هنا) | فرع الأندرويد (fix/update-117) |
|---|---|---|
| `firebase_core` | **3.13.0** | 3.8.0 |
| `firebase_auth` | **5.5.0** | 5.3.3 |

السبب: بلجن ويندوز في `firebase_auth` 5.3.3 مش بيتبني مع Flutter client wrapper الحالي
(`error C2665` في `windows/flutter/ephemeral/cpp_client_wrapper/include/flutter/encodable_value.h`).
الترقية دي بتصلّح ويندوز بس.

**قبل أي دمج على فرع الأندرويد: لازم إعادة بناء واختبار الأندرويد** بنفس الإصدارات دي
(تسجيل دخول، إشعارات، Firestore) — أو تثبيت الأندرويد على 3.8.0/5.3.3 في `dependency_overrides`
لو الترقية كسرت حاجة هناك. متسيبهمش يتسللوا لبناء الأندرويد من غير اختبار.

## ٢. اللي ملف ٣ لسه ناقصه

- **§4.2 تسجيل الشاشة اتشال بالكامل (أمر A-01).** الجلسات بتتسجل من «بوت فهمت» على
  السيرفر. اتشال من ويندوز: `lib/core/capture/session_recorder.dart`،
  `session_watermark.dart`، `windows/runner/session_recorder.cpp`، وقناة
  `fahemt/session_recorder` في الـworkflow. مفيش أي التقاط شاشة أو مايك من جهاز المستخدم.
  مكافئ `FLAG_SECURE` على ويندوز شغال: `SetWindowDisplayAffinity(WDA_EXCLUDEFROMCAPTURE)`
  عبر `windows/runner/screen_protection_channel.cpp` (W-37).
- **المثبّت غير موقّع.** التوقيع (`signtool`) والتوقيع EdDSA بيحصلوا بس لو الأسرار
  (`WINDOWS_CERT_*` / `UPDATE_PRIVATE_KEY`) موجودة. من غيرها Windows بيطلع تحذير SmartScreen
  للمستخدم أول مرة.

## ٣. حاجات في الـ CI لازم تفضل زي ما هي

- **مولّد CMake**: Flutter (3.24/3.29/3.35) بيطلب `Visual Studio 16 2019` بشكل ثابت، وصورة
  `windows-latest` فيها VS 2026 (18) + VS2022 اللي بنسطّبه. الحل الحالي: خطوة
  «Force the VS2022 generator in flutter_tools» بتستبدل اسم المولّد جوه
  `packages/flutter_tools/lib/src` وتمسح `flutter_tools.snapshot` عشان الأداة تتبني تاني.
- **`CMAKE_POLICY_VERSION_MINIMUM=3.5`** على مستوى الـ job: Firebase C++ SDK و pdfium
  بيطلبوا `cmake_minimum_required` أقدم من 3.5 وCMake الحديث بيرفضها.
- **`CL=/D_CRT_SECURE_NO_WARNINGS`**: هيدرات Firebase بتستخدم `strncpy` وMSVC بيحوّل
  تحذير C4996 لخطأ C2220.
- **استبعاد بلجن agora** من بناء ويندوز: الجلسات في تطبيق الموبايل بس (قرار المنتج)،
  وSDK بتاعه بيفشل الاستخراج من symlink.
- **رقم المثبّت** بييجي من `pubspec.yaml` (`/DAppVersion=$ver` لـ ISCC)، فمفيش رقمين.
