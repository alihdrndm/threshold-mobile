import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threshold_mobile/app.dart';
import 'package:threshold_mobile/core/db/app_database.dart';
import 'package:threshold_mobile/core/router/app_router.dart';
import 'package:threshold_mobile/core/unlock/delayed_switch.dart';
import 'package:threshold_mobile/features/tasks/presentation/providers.dart';

/// No way around the threshold: a lock that fails keeps it standing, and
/// the shortcut corners are exactly what Settings says they are.
const _unlock = MethodChannel('threshold/unlock');

/// Every method the app sent the phone, in order.
final _calls = <String>[];

/// The phone, as the ritual sees it. [lockWorks] decides `lockNow`.
void _fakePhone(WidgetTester tester, {required bool lockWorks}) {
  _calls.clear();
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_unlock,
      (call) async {
    _calls.add(call.method);
    switch (call.method) {
      case 'openErrand':
        return true;
      case 'lockNow':
        return lockWorks;
      case 'appInfo':
        final pkg = call.arguments as String;
        return {
          'package': pkg,
          'label': {'dialer': 'Phone', 'com.whatsapp': 'WhatsApp'}[pkg] ??
              'App $pkg',
          'icon': null,
        };
    }
    return null;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger
      .setMockMethodCallHandler(_unlock, null));
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<AppDatabase> _openRitual(WidgetTester tester,
    {Map<String, String> settings = const {}}) async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  for (final e in settings.entries) {
    await tester.runAsync(() => db
        .into(db.settingsKV)
        .insertOnConflictUpdate(
            SettingsKVCompanion.insert(key: e.key, value: e.value)));
  }
  await tester.pumpWidget(ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db)],
    child: const ThresholdApp(),
  ));
  await _settle(tester);
  appRouter.push('/ritual');
  await _settle(tester);
  expect(find.text('What are you here for?'), findsOneWidget);
  return db;
}

Future<void> _tearDownApp(WidgetTester tester) async {
  // appRouter is global: a ritual left standing would sit under the next
  // test's ritual and survive its pop.
  while (appRouter.canPop()) {
    appRouter.pop();
    await tester.pump(const Duration(milliseconds: 400));
  }
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
}

void main() {
  testWidgets('a lock that fails keeps the ritual up and says why',
      (tester) async {
    _fakePhone(tester, lockWorks: false);
    await _openRitual(tester);

    await tester.tap(find.text('FOR NOTHING'));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 1));
    await _settle(tester);

    expect(find.text('What are you here for?'), findsOneWidget,
        reason: 'a failed lock must not hand over the phone');
    expect(find.text('Locking is off. Turn it on in Settings after Begin.'),
        findsOneWidget);
    await _tearDownApp(tester);
  });

  testWidgets('a lock that works takes the ritual away', (tester) async {
    _fakePhone(tester, lockWorks: true);
    await _openRitual(tester);

    await tester.tap(find.text('FOR NOTHING'));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 1));
    await _settle(tester);

    expect(find.text('What are you here for?'), findsNothing);
    await _tearDownApp(tester);
  });

  testWidgets('the corners show the chosen apps', (tester) async {
    _fakePhone(tester, lockWorks: true);
    await _openRitual(tester);

    expect(find.text('Phone'), findsOneWidget);
    expect(find.text('WhatsApp'), findsOneWidget);
    await _tearDownApp(tester);
  });

  testWidgets('an errand keeps the sentry standing after the ritual goes',
      (tester) async {
    _fakePhone(tester, lockWorks: true);
    await _openRitual(tester);

    await tester.tap(find.text('WhatsApp'));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 1));
    await _settle(tester);

    expect(find.text('What are you here for?'), findsNothing);
    final opened = _calls.lastIndexOf('openErrand');
    expect(opened, isNonNegative);
    expect(_calls.sublist(opened), isNot(contains('standDown')),
        reason: 'a late standDown from dispose would cancel errand mode, '
            'and the whole phone would be one swipe home away');
    await _tearDownApp(tester);
  });

  testWidgets('shortcuts off leaves no corners', (tester) async {
    _fakePhone(tester, lockWorks: true);
    await _openRitual(tester, settings: {
      errandSetting.key: 'off|dialer,com.whatsapp',
    });

    expect(find.text('Phone'), findsNothing);
    expect(find.text('WhatsApp'), findsNothing);
    await _tearDownApp(tester);
  });

  testWidgets('a corner waiting out its day is not there yet', (tester) async {
    _fakePhone(tester, lockWorks: true);
    final later = DateTime.now().add(const Duration(hours: 23));
    await _openRitual(tester, settings: {
      errandSetting.key: 'on|dialer,com.whatsapp',
      '${errandSetting.key}.pending': 'on|dialer,com.android.chrome',
      '${errandSetting.key}.at': '${later.millisecondsSinceEpoch}',
    });

    expect(find.text('WhatsApp'), findsOneWidget);
    expect(find.text('App com.android.chrome'), findsNothing);
    await _tearDownApp(tester);
  });
}
