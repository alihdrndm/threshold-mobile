import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:threshold_mobile/core/unlock/threshold_gate.dart';

void main() {
  group('ThresholdGate', () {
    late List<String> pushed;
    late int pops;
    late Completer<void> onScreen;
    late ThresholdGate gate;

    setUp(() {
      pushed = [];
      pops = 0;
      onScreen = Completer<void>();
      gate = ThresholdGate(
        push: (location) {
          pushed.add(location);
          // Like go_router: the future resolves when the surface pops.
          return onScreen.future;
        },
        pop: () {
          pops++;
          if (!onScreen.isCompleted) onScreen.complete();
        },
      );
    });

    test('a second arrival never stacks on an open threshold', () async {
      unawaited(gate.open('/ritual'));
      await Future<void>.delayed(Duration.zero);
      expect(gate.isOpen, isTrue);

      await gate.open('/ritual'); // the unlock that used to stack
      expect(pushed, ['/ritual'], reason: 'exactly one ritual');
    });

    test('two arrivals racing through the same tick open one surface',
        () async {
      // The old guard was read, then two SQLite round-trips were awaited
      // before pushing — wide enough for both to pass. The flag is now set
      // synchronously, so this cannot happen.
      unawaited(gate.open('/ritual'));
      unawaited(gate.open('/checkin/1'));
      await Future<void>.delayed(Duration.zero);
      expect(pushed, ['/ritual']);
    });

    test('the screen going dark dismisses it, and the next one is fresh',
        () async {
      unawaited(gate.open('/ritual'));
      await Future<void>.delayed(Duration.zero);

      gate.dismiss();
      await Future<void>.delayed(Duration.zero);
      expect(pops, 1);
      expect(gate.isOpen, isFalse, reason: 'the door closed with the phone');

      // A fresh push is allowed again — a new screen, new state.
      onScreen = Completer<void>();
      unawaited(gate.open('/ritual'));
      await Future<void>.delayed(Duration.zero);
      expect(pushed, ['/ritual', '/ritual']);
    });

    test('dismiss on a closed gate pops nothing', () {
      gate.dismiss();
      expect(pops, 0,
          reason: 'the screen going dark on the board must not pop it');
    });

    // The bypass, in the one line that used to allow it. Leaving for the
    // home screen reached this gate through onPause and popped the ritual,
    // and only the screen going dark is supposed to do that. Nothing now
    // calls dismiss on a departure - so a gate left alone stays open, and
    // the native sentry brings the surface back.
    test('a departure that is not a lock leaves the threshold standing',
        () async {
      unawaited(gate.open('/ritual'));
      await Future<void>.delayed(Duration.zero);

      // The user swiped home: no screenOff, therefore no dismiss.
      expect(pops, 0);
      expect(gate.isOpen, isTrue,
          reason: 'the ritual is still owed an answer');

      // And it is still the same one - no second ritual stacks on it.
      await gate.open('/ritual');
      expect(pushed, ['/ritual']);
    });

    test('the flag clears when the user leaves by the back gesture',
        () async {
      unawaited(gate.open('/ritual'));
      await Future<void>.delayed(Duration.zero);
      onScreen.complete(); // go_router resolves the push future on pop
      await Future<void>.delayed(Duration.zero);
      expect(gate.isOpen, isFalse);
    });
  });
}
