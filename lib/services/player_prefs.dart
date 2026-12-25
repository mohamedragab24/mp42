import 'package:shared_preferences/shared_preferences.dart';

/// تفضيلات المشغل على ويندوز (W-27): سرعة التشغيل بتتحفظ وتتطبّق على كل فيديو.
class PlayerPrefs {
  PlayerPrefs._();

  static const String speedKey = 'player_speed';
  static const double defaultSpeed = 1.0;

  /// السرعات المتاحة بالترتيب اللي في الخطة.
  static const List<double> speeds = <double>[0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];

  static Future<double> speed() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final v = sp.getDouble(speedKey);
      if (v != null && v > 0) return v;
    } catch (_) {}
    return defaultSpeed;
  }

  static Future<void> setSpeed(double v) async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setDouble(speedKey, v);
    } catch (_) {}
  }
}
