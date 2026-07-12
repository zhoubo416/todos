import 'package:connectivity_plus/connectivity_plus.dart';
import 'sync_service.dart';

class SyncStarter {
  SyncStarter(this._sync);
  final SyncService _sync;

  void start() {
    _sync.syncNow();
    Connectivity().onConnectivityChanged.listen((results) {
      final online = results.any((r) => r != ConnectivityResult.none);
      if (online) _sync.syncNow();
    });
  }
}
