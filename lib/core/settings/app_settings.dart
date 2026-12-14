import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 轻量偏好设置：倍速、音量、硬解开关。
class AppSettings extends ChangeNotifier {
  AppSettings._(this._prefs);

  final SharedPreferences _prefs;

  static const String _kRate = 'player.rate';
  static const String _kVolume = 'player.volume';
  static const String _kHwdec = 'player.hwdec';

  static Future<AppSettings> load() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return AppSettings._(prefs);
  }

  double get rate => _prefs.getDouble(_kRate) ?? 1.0;

  double get volume => _prefs.getDouble(_kVolume) ?? 100.0;

  bool get hardwareDecoding => _prefs.getBool(_kHwdec) ?? true;

  Future<void> setRate(double value) async {
    await _prefs.setDouble(_kRate, value);
    notifyListeners();
  }

  Future<void> setVolume(double value) async {
    await _prefs.setDouble(_kVolume, value);
    notifyListeners();
  }

  Future<void> setHardwareDecoding(bool value) async {
    await _prefs.setBool(_kHwdec, value);
    notifyListeners();
  }
}
