import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 轻量偏好设置：倍速、音量、硬解开关。
class AppSettings extends ChangeNotifier {
  AppSettings._(this._prefs);

  final SharedPreferences _prefs;

  static const String _kRate = 'player.rate';
  static const String _kVolume = 'player.volume';
  static const String _kHwdec = 'player.hwdec';
  static const String _kOutputHeight = 'player.outputHeight';

  static Future<AppSettings> load() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    return AppSettings._(prefs);
  }

  double get rate => _prefs.getDouble(_kRate) ?? 1.0;

  double get volume => _prefs.getDouble(_kVolume) ?? 100.0;

  bool get hardwareDecoding => _prefs.getBool(_kHwdec) ?? true;

  /// 输出分辨率上限（视频输出纹理的高度）：0=跟随视频，1080/1440/2160 = 1080p / 2K / 4K。
  ///
  /// 4K 片源在小屏或弱 GPU 上可以降到 1080p / 2K 出图：解码照常，出图纹理变小，
  /// 省的是 GPU 合成与填充带宽，观感在手机屏上基本无损。
  int get outputHeight => _prefs.getInt(_kOutputHeight) ?? 0;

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

  Future<void> setOutputHeight(int value) async {
    await _prefs.setInt(_kOutputHeight, value);
    notifyListeners();
  }
}
