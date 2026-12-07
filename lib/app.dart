import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/router/app_router.dart';
import 'core/theme/theme.dart';
import 'core/unlock/delayed_switch.dart';
import 'core/unlock/doorkeeper.dart';
import 'core/unlock/phone.dart';
import 'core/unlock/threshold_gate.dart';
import 'features/board_sync/presentation/board_sync_providers.dart';
import 'features/calendar_sync/presentation/sync_providers.dart';
import 'features/ritual/presentation/ritual_providers.dart';
import 'features/tasks/presentation/providers.dart';

class ThresholdApp extends ConsumerStatefulWidget {
  const ThresholdApp({super.key});

  @override
  ConsumerState<ThresholdApp> createState() => _ThresholdAppState();
}

class _ThresholdAppState extends ConsumerState<ThresholdApp> {
  AppLifecycleListener? _lifecycle;

  /// One door at a time, and it closes when the phone does.
  late final _gate = ThresholdGate(
    push: (location) => appRouter.push(location),
    pop: appRouter.pop,
  );

  @override
  void initState() {
    super.initState();
    // On open and on every return: missed repeats roll forward and a sync
    // pass runs — the mobile stand-in for the desktop's resident clock.
    // (The pass itself rolls first, then drains the outbox, then pulls.)
    // The doorkeeper's verdict: which threshold this open came through.
    // Cold starts consume the stored route; warm arrivals stream in.
    Doorkeeper.listen(onRoute: _arrive, onScreenOff: _gate.dismiss);
    // The check-in meets the session's end on time, over any app: one
    // alarm, always matching the running session. Begin, Continue, End
    // session and settle all move through this stream, so none of them
    // has to remember the alarm.
    ref.listenManual(runningSessionProvider, (_, next) {
      final session = next.value;
      if (session == null) {
        unawaited(Phone.cancelCheckin());
      } else {
        // A second past the end, so settle() sees it as ended.
        unawaited(Phone.scheduleCheckin(DateTime.fromMillisecondsSinceEpoch(
            (session.endsTs + 1) * 1000)));
      }
    }, fireImmediately: true);
    Future(() async {
      final route = await Doorkeeper.consumeRoute();
      if (route != null) _arrive(route);
      await _assertDoor();
      await _settleSessions();
      await ref.read(taskRepositoryProvider).rollPastRepeats();
      await ref.read(calendarStatusProvider.notifier).syncNow();
      if (ref.read(firebaseReadyProvider)) {
        await ref.read(boardSyncProvider).start();
      }
    });
    _lifecycle = AppLifecycleListener(
      // Deliberately no onPause. A screen lock and a home swipe produce
      // the identical inactive→hidden→paused run, and the callback that
      // used to sit here could not tell them apart — so every swipe home
      // read as a lock, popped the ritual, and that was the bypass. The
      // threshold now dies on one signal only: `screenOff`, which the
      // native side sends when the screen genuinely goes dark.
      onResume: () async {
        final route = await Doorkeeper.consumeRoute();
        if (route != null) _arrive(route);
        // Every resume re-asserts the doorkeeper — cheap when it is
        // already standing, decisive when OneUI took it down. It is also
        // where a closing that has waited out its day finally lands.
        await _assertDoor();
        await _settleSessions();
        await ref.read(taskRepositoryProvider).rollPastRepeats();
        await ref.read(calendarStatusProvider.notifier).syncNow();
        if (ref.read(firebaseReadyProvider)) {
          await ref.read(boardSyncProvider).start();
        }
      },
    );
  }

  /// Route an unlock to its threshold — unless a check-in is owed, which
  /// outranks both doors.
  void _arrive(String route) {
    Future(() async {
      if (_gate.isOpen) return;
      final awaiting =
          await ref.read(ritualRepositoryProvider).settle();
      if (awaiting != null) {
        await _gate.open('/checkin/${awaiting.id}');
        return;
      }
      // A running session already holds the commitment: no new ritual on
      // top of it. The unlock meets the session instead, and once that
      // screen goes — back to work, ended early, or out of time — a session
      // that is now over gets its check-in straight away.
      final repo = ref.read(ritualRepositoryProvider);
      final running = await repo.runningSession();
      if (running != null) {
        if (route != 'ritual') return;
        await _gate.open('/session');
        final ended = await repo.settle();
        if (ended != null) await _gate.open('/checkin/${ended.id}');
        return;
      }
      // The unlock that finds a closing come due is the last one the door
      // answers: it closes now instead of opening.
      if (!await _doorOpen()) {
        await Doorkeeper.stop();
        return;
      }
      if (route == 'ritual') {
        await _gate.open('/ritual');
      } else if (route == 'quote') {
        await _gate.open('/quote');
      }
    });
  }

  /// Whether the door stands, by the settings and the clock: a close
  /// waits [kLoosenDelay] before it counts.
  Future<bool> _doorOpen() async {
    final s = await ref.read(taskRepositoryProvider).watchSettings().first;
    return doorSetting.current(s, DateTime.now()) == 'open';
  }

  Future<void> _assertDoor() async =>
      await _doorOpen() ? Doorkeeper.start() : Doorkeeper.stop();

  /// Sessions live by the clock even when nothing routed us here: a session
  /// past its end starts awaiting, one past the grace lapses, and an owed
  /// check-in is auto-opened ("also auto-routed on app open").
  Future<void> _settleSessions() async {
    final awaiting = await ref.read(ritualRepositoryProvider).settle();
    if (awaiting != null) {
      // Never awaited: the gate's future lives as long as the surface is
      // on screen, and the startup chain behind this (roll-forward, sync)
      // must not wait for the user to answer a check-in.
      unawaited(_gate.open('/checkin/${awaiting.id}'));
    }
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider).value ?? const {};
    final mode = switch (settings['appearance']) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    final platformDark =
        MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    final dark = switch (mode) {
      ThemeMode.system => platformDark,
      ThemeMode.dark => true,
      ThemeMode.light => false,
    };
    final colors = dark ? ThresholdColors.dark : ThresholdColors.light;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyleFor(colors),
      child: MaterialApp.router(
        title: 'Threshold',
        debugShowCheckedModeBanner: false,
        theme: thresholdTheme(ThresholdColors.light),
        darkTheme: thresholdTheme(ThresholdColors.dark),
        themeMode: mode,
        routerConfig: appRouter,
      ),
    );
  }
}
