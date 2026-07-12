import 'package:flutter_test/flutter_test.dart';
import 'package:todolist/data/sync/sync_merger.dart';

void main() {
  final t0 = DateTime.utc(2026, 7, 11, 8);
  final t1 = DateTime.utc(2026, 7, 11, 9);

  test('本地不存在该行时,应接受远端', () {
    expect(shouldAcceptRemote(localUpdatedAt: null, remoteUpdatedAt: t0), isTrue);
  });

  test('远端更新时间更新时,接受远端(LWW)', () {
    expect(shouldAcceptRemote(localUpdatedAt: t0, remoteUpdatedAt: t1), isTrue);
  });

  test('本地更新时间更新或相等时,拒绝远端', () {
    expect(shouldAcceptRemote(localUpdatedAt: t1, remoteUpdatedAt: t0), isFalse);
    expect(shouldAcceptRemote(localUpdatedAt: t0, remoteUpdatedAt: t0), isFalse);
  });
}
