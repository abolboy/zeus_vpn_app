import 'package:shared_preferences/shared_preferences.dart';
import 'vpn_engine.dart';

class ZeusPrefs {
  static const _kEngine = 'vpn_engine';

  static Future<VpnEngine> getEngine() async {
    final sp = await SharedPreferences.getInstance();
    return VpnEngine.fromStorage(sp.getString(_kEngine));
  }

  static Future<void> setEngine(VpnEngine e) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_kEngine, e.storageKey);
  }
}
