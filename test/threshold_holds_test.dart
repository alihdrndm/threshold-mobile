import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threshold_mobile/app.dart';
import 'package:threshold_mobile/core/db/app_database.dart';
import 'package:threshold_mobile/core/router/app_router.dart';
import 'package:threshold_mobile/features/tasks/presentation/providers.dart';

/// The threshold has to hold. Both surfaces that meet an unlock refuse the
/// system back gesture, which before this was a one-swipe way out of a
/// question the app had just asked.
///
/// The home gesture is the other half of the same fix and cannot be tested
/// here: it is answered natively (onUserLeaveHint plus the accessibility
/// backstop), and the Dart side's only remaining part is what it no longer
/// does — see threshold_gate_test.dart, where a departure is asserted not
/// to dismiss.
Future<void> _pumpApp(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const ThresholdApp(),
    ),
  );
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Drift streams and the ritual's opening queries land on real
/// microtasks, so a bare pump is not enough to see the surface.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _tearDownApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
}

void main() {
  testWidgets('the back gesture does not dismiss the ritual', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await _pumpApp(tester, db);

    appRouter.push('/ritual');
    await _settle(tester);
    expect(find.text('What are you here for?'), findsOneWidget);

    // handlePopRoute is exactly what the platform sends for a back gesture:
    // it reaches Navigator.maybePop, which PopScope(canPop: false) refuses.
    await tester.binding.handlePopRoute();
    await _settle(tester);

    expect(find.text('What are you here for?'), findsOneWidget,
        reason: 'a swipe from the edge is not an answer to the question');

    // Twice, because a guard that only survives one press is not a guard.
    await tester.binding.handlePopRoute();
    await _settle(tester);
    expect(find.text('What are you here for?'), findsOneWidget);

    await _tearDownApp(tester);
  });

  testWidgets('the back gesture does not dismiss the quote', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await _pumpApp(tester, db);

    appRouter.push('/quote');
    await _settle(tester);

    await tester.binding.handlePopRoute();
    await _settle(tester);

    // The week is what sits underneath; seeing it would mean the quote
    // route had been popped out from under the user.
    expect(
        find.text('Connect Google Calendar in Settings to see your week.'),
        findsNothing,
        reason: 'the quote is still covering the shell');

    await _tearDownApp(tester);
  });
}
