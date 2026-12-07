import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threshold_mobile/app.dart';
import 'package:threshold_mobile/core/db/app_database.dart';
import 'package:threshold_mobile/core/router/app_router.dart';
import 'package:threshold_mobile/features/ritual/data/ritual_repository.dart';
import 'package:threshold_mobile/features/tasks/presentation/providers.dart';

/// The session's end meets you: an alarm always matches the running
/// session, and "Did it" puts the phone back down.
const _channel = MethodChannel('threshold/unlock');
final _calls = <MethodCall>[];

void _fakePhone(WidgetTester tester) {
  _calls.clear();
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel,
      (call) async {
    _calls.add(call);
    return call.method == 'lockNow' ? true : null;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger
      .setMockMethodCallHandler(_channel, null));
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _pumpApp(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db)],
    child: const ThresholdApp(),
  ));
  await _settle(tester);
}

Future<void> _tearDownApp(WidgetTester tester) async {
  while (appRouter.canPop()) {
    appRouter.pop();
    await tester.pump(const Duration(milliseconds: 400));
  }
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
}

void main() {
  testWidgets('a running session arms the check-in for its end',
      (tester) async {
    _fakePhone(tester);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await _pumpApp(tester, db);

    await tester.runAsync(() => RitualRepository(db)
        .beginSession(intentionText: 'write', durationMin: 25));
    await _settle(tester);

    final session = await tester.runAsync(
        () => db.select(db.sessions).getSingle());
    final armed = _calls.lastWhere((c) => c.method == 'scheduleCheckin');
    expect(armed.arguments, (session!.endsTs + 1) * 1000);
    await _tearDownApp(tester);
  });

  testWidgets('"Did it" locks the phone', (tester) async {
    _fakePhone(tester);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    // A session that ended a minute ago, waiting for its answer.
    final past = DateTime.now().subtract(const Duration(minutes: 26));
    await tester.runAsync(() => RitualRepository(db, clock: () => past)
        .beginSession(intentionText: 'write', durationMin: 25));
    final awaiting =
        await tester.runAsync(() => RitualRepository(db).settle());
    await _pumpApp(tester, db);

    appRouter.push('/checkin/${awaiting!.id}');
    await _settle(tester);
    await tester.tap(find.text('Did it'));
    await _settle(tester);

    expect(_calls.map((c) => c.method), contains('lockNow'));
    await _tearDownApp(tester);
  });

  testWidgets('"Did it" on a task session finishes the task', (tester) async {
    _fakePhone(tester);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.runAsync(() => db.into(db.tasks).insert(
        TasksCompanion.insert(
            uid: 't1',
            title: 'Upwork profile',
            createdTs: '2026-12-08T00:00:00',
            updatedTs: 0)));
    final past = DateTime.now().subtract(const Duration(minutes: 2));
    await tester.runAsync(() => RitualRepository(db, clock: () => past)
        .beginSession(
            intentionText: 'Upwork profile',
            taskUid: 't1',
            taskTitle: 'Upwork profile',
            durationMin: 1));
    final awaiting =
        await tester.runAsync(() => RitualRepository(db).settle());
    await _pumpApp(tester, db);

    appRouter.push('/checkin/${awaiting!.id}');
    await _settle(tester);
    await tester.tap(find.text('Did it'));
    await _settle(tester);

    final task = await tester.runAsync(() => (db.select(db.tasks)
          ..where((t) => t.uid.equals('t1')))
        .getSingle());
    expect(task!.status, 'done');
    expect(task.updatedTs, greaterThan(0),
        reason: 'a fresh clock is what the board sync pushes on');
    await _tearDownApp(tester);
  });

  testWidgets('an unlock mid-session meets the session, not the ritual',
      (tester) async {
    _fakePhone(tester);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.runAsync(() => RitualRepository(db).beginSession(
        intentionText: 'write the report', ifThen: 'stand up', durationMin: 25));
    await _pumpApp(tester, db);

    await _unlock(tester);
    expect(find.text('What are you here for?'), findsNothing);
    expect(find.text('You’re here to\nwrite the report.'), findsOneWidget);
    expect(find.text('If you drift: stand up.'), findsOneWidget);
    expect(find.text('25 minutes left of 25'), findsOneWidget);

    // Ending early is answered at once, by the check-in.
    await tester.tap(find.text('END SESSION'));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 1));
    await _settle(tester);
    expect(find.text('Did it'), findsOneWidget);
    await _tearDownApp(tester);
  });

  testWidgets('back to it steps out of the way', (tester) async {
    _fakePhone(tester);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.runAsync(() => RitualRepository(db)
        .beginSession(intentionText: 'write', durationMin: 25));
    await _pumpApp(tester, db);

    await _unlock(tester);
    await tester.tap(find.text('Back to it'));
    await _settle(tester);
    expect(_calls.map((c) => c.method), contains('goBack'));
    expect(find.text('Back to it'), findsNothing);
    await _tearDownApp(tester);
  });
}

/// What the doorkeeper sends on every unlock.
Future<void> _unlock(WidgetTester tester) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    _channel.name,
    _channel.codec.encodeMethodCall(const MethodCall('route', 'ritual')),
    (_) {},
  );
  await _settle(tester);
  await tester.pump(const Duration(seconds: 1));
  await _settle(tester);
}
