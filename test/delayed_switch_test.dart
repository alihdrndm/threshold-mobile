import 'package:flutter_test/flutter_test.dart';
import 'package:threshold_mobile/core/unlock/delayed_switch.dart';

void main() {
  final t0 = DateTime(2026, 12, 7, 23);
  Map<String, String> apply(Map<String, String> s, Map<String, String> w) =>
      {...s, ...w};

  group('door', () {
    test('starts open', () {
      expect(doorSetting.current(const {}, t0), 'open');
    });

    test('closing waits 24 h, then lands', () {
      final s = apply(const {}, doorSetting.request(const {}, 'closed', t0));
      expect(doorSetting.current(s, t0), 'open');
      expect(
        doorSetting.current(s, t0.add(const Duration(hours: 23, minutes: 59))),
        'open',
      );
      expect(doorSetting.pending(s, t0)?.value, 'closed');
      expect(doorSetting.current(s, t0.add(kLoosenDelay)), 'closed');
      expect(doorSetting.pending(s, t0.add(kLoosenDelay)), isNull);
    });

    test('opening is instant and drops a waiting close', () {
      var s = apply(const {}, doorSetting.request(const {}, 'closed', t0));
      s = apply(s, doorSetting.request(s, 'open', t0));
      expect(doorSetting.pending(s, t0), isNull);
      expect(doorSetting.current(s, t0.add(kLoosenDelay * 2)), 'open');
    });

    test('reopening a closed door is instant', () {
      var s = apply(const {}, doorSetting.request(const {}, 'closed', t0));
      final later = t0.add(kLoosenDelay);
      s = apply(s, doorSetting.request(s, 'open', later));
      expect(doorSetting.current(s, later), 'open');
    });

    test('cancel keeps the door as it is', () {
      var s = apply(const {}, doorSetting.request(const {}, 'closed', t0));
      s = apply(s, doorSetting.cancel(s, t0));
      expect(doorSetting.current(s, t0.add(kLoosenDelay * 2)), 'open');
    });
  });

  group('errands', () {
    String cur(Map<String, String> s, [DateTime? at]) =>
        errandSetting.current(s, at ?? t0);

    test('default is today: dialer and WhatsApp, on', () {
      final e = ErrandApps.parse(cur(const {}));
      expect(e.on, isTrue);
      expect(e.reachable, {'dialer', 'com.whatsapp'});
    });

    test('switching off is instant', () {
      final off = ErrandApps.parse(cur(const {})).copyWith(on: false);
      final s = apply(
          const {}, errandSetting.request(const {}, off.encode(), t0));
      expect(ErrandApps.parse(cur(s)).reachable, isEmpty);
      // The apps are remembered for when it comes back on.
      expect(ErrandApps.parse(cur(s)).slots, ['dialer', 'com.whatsapp']);
    });

    test('switching back on is instant', () {
      final off = ErrandApps.parse(cur(const {})).copyWith(on: false);
      var s = apply(
          const {}, errandSetting.request(const {}, off.encode(), t0));
      s = apply(s, errandSetting.request(s, off.copyWith(on: true).encode(), t0));
      expect(ErrandApps.parse(cur(s)).reachable, {'dialer', 'com.whatsapp'});
    });

    test('swapping in a new app is instant', () {
      final swap = ErrandApps.parse(cur(const {}))
          .copyWith(slot: 1, app: 'com.android.calculator2');
      final s = apply(
          const {}, errandSetting.request(const {}, swap.encode(), t0));
      expect(ErrandApps.parse(cur(s)).reachable,
          {'dialer', 'com.android.calculator2'});
      expect(errandSetting.pending(s, t0), isNull);
    });

    test('a change waiting from the old rule is replaced at once', () {
      final later = t0.add(const Duration(hours: 23));
      final s = apply({
        errandSetting.key: 'on|dialer,com.whatsapp',
        '${errandSetting.key}.pending': 'on|dialer,com.android.chrome',
        '${errandSetting.key}.at': '${later.millisecondsSinceEpoch}',
      }, errandSetting.request(const {}, 'on|dialer,com.android.calculator2', t0));
      expect(ErrandApps.parse(cur(s)).reachable,
          {'dialer', 'com.android.calculator2'});
      expect(errandSetting.pending(s, t0), isNull);
    });

    test('emptying a slot is instant', () {
      final narrow =
          ErrandApps.parse(cur(const {})).copyWith(slot: 1, app: '');
      final s = apply(
          const {}, errandSetting.request(const {}, narrow.encode(), t0));
      expect(ErrandApps.parse(cur(s)).reachable, {'dialer'});
    });

    test('changing apps while off is instant: nothing becomes reachable', () {
      final off = ErrandApps.parse(cur(const {})).copyWith(on: false);
      var s = apply(
          const {}, errandSetting.request(const {}, off.encode(), t0));
      final swapped = off.copyWith(slot: 1, app: 'com.android.chrome');
      s = apply(s, errandSetting.request(s, swapped.encode(), t0));
      expect(ErrandApps.parse(cur(s)).slots, ['dialer', 'com.android.chrome']);
      expect(errandSetting.pending(s, t0), isNull);
    });
  });
}
