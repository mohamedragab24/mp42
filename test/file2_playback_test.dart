import 'package:fahmani/hub/requests_screens.dart';
import 'package:fahmani/services/pricing_service.dart';
import 'package:fahmani/widgets/desktop_playback_key.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const pricing = SessionPricing(
  version: 'test', currencyInSentence: 'جنيها', currencyInTable: 'ج.م',
  types: [SessionTypeOption(id: 'voice', label: 'صوت'), SessionTypeOption(id: 'video', label: 'فيديو')],
  durations: [SessionDurationOption(minutes: 30, label: '٣٠ دقيقة')],
  floors: {'video': {'30': 100}, 'voice': {'30': 80}},
  texts: {'twoPeopleLine': 'الاستفهام بين شخصين فقط'}, consent: {},
);
const warning = 'تطبيق سطح المكتب يوفر أمانًا أقل ضد التسريب';

void main() {
  testWidgets('request shows desktop policy only for video', (tester) async {
    await tester.binding.setSurfaceSize(const Size(850, 1350));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: CreateRequestScreen(previewPricing: pricing)));
    expect(find.byType(DesktopPlaybackKey), findsNothing);
    await tester.tap(find.text('فيديو'));
    await tester.pumpAndSettle();
    expect(find.text(warning), findsOneWidget);
    expect(tester.getTopLeft(find.byType(DesktopPlaybackKey)).dy,
        lessThan(tester.getTopLeft(find.text('الاستفهام بين شخصين فقط')).dy));
    await tester.tap(find.text('صوت'));
    await tester.pumpAndSettle();
    expect(find.byType(DesktopPlaybackKey), findsNothing);
  });

  testWidgets('offer inherits the request policy and can change it without hiding the warning', (tester) async {
    await tester.binding.setSurfaceSize(const Size(850, 1350));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: MakeOfferScreen(
      requestId: 'preview', previewPricing: pricing,
      previewRequest: {'title': 'طلب تجريبي', 'sessionType': 'video', 'sessionDuration': 30, 'asker_desktop_playback': 'mobile_tablet_desktop'},
    )));
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    expect(find.text(warning), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    expect(find.text(warning), findsOneWidget);
  });
}
