import 'package:shared_preferences/shared_preferences.dart';

class SyncCursor {
  String _prefKey(String name) => 'sync_cursor_$name';

  Future<DateTime> get(String name) async {
    final prefs = await SharedPreferences.getInstance();
    final ms = prefs.getInt(_prefKey(name));
    if (ms == null) {
      return DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    }
    return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  }

  Future<void> set(String name, DateTime ts) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_prefKey(name), ts.toUtc().millisecondsSinceEpoch);
  }
}
