import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../features/board/presentation/board_screen.dart';
import '../../features/overview/presentation/overview_screen.dart';
import '../../features/ritual/presentation/checkin_screen.dart';
import '../../features/ritual/presentation/quote_screen.dart';
import '../../features/ritual/presentation/ritual_screen.dart';
import '../../features/ritual/presentation/session_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../../features/week/presentation/week_screen.dart';
import '../theme/theme.dart';
import '../widgets/caps_label.dart';

/// Four tabs in a stateful shell; the threshold surfaces (/ritual, /quote,
/// /checkin) live outside it, fullscreen and always dark.
final appRouter = GoRouter(
  // The week greets you first — the user's call: the day's shape before
  // the board's list.
  initialLocation: '/week',
  routes: [
    GoRoute(path: '/ritual', builder: (_, _) => const RitualScreen()),
    GoRoute(path: '/quote', builder: (_, _) => const QuoteScreen()),
    GoRoute(path: '/session', builder: (_, _) => const SessionScreen()),
    GoRoute(
      path: '/checkin/:id',
      builder: (_, state) => CheckinScreen(
        sessionId: int.tryParse(state.pathParameters['id'] ?? '') ?? -1,
      ),
    ),
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => _Shell(shell: shell),
      branches: [
        StatefulShellBranch(routes: [
          GoRoute(path: '/board', builder: (_, _) => const BoardScreen()),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(
            path: '/week',
            builder: (_, _) => const WeekScreen(),
          ),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(
            path: '/overview',
            builder: (_, _) => const OverviewScreen(),
          ),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(
            path: '/settings',
            builder: (_, _) => const SettingsScreen(),
          ),
        ]),
      ],
    ),
  ],
);

class _Shell extends StatelessWidget {
  const _Shell({required this.shell});

  final StatefulNavigationShell shell;

  static const _tabs = [
    (Icons.grid_view_rounded, 'Board'),
    (Icons.calendar_view_week_rounded, 'Week'),
    (Icons.timeline_rounded, 'Overview'),
    (Icons.tune_rounded, 'Settings'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleSpacing: AppSpacing.lg,
        title: Text(
          'Threshold',
          style: AppTypography.body.copyWith(
            color: c.ink,
            fontWeight: FontWeight.w500,
            letterSpacing: -0.2,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: c.borderSubtle),
        ),
      ),
      body: shell,
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: c.surface,
          border: Border(top: BorderSide(color: c.borderSubtle)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 56,
            child: Row(
              children: [
                for (var i = 0; i < _tabs.length; i++)
                  Expanded(
                    child: InkWell(
                      onTap: () => shell.goBranch(
                        i,
                        initialLocation: i == shell.currentIndex,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            _tabs[i].$1,
                            size: 20,
                            color: i == shell.currentIndex ? c.ink : c.inkMuted,
                          ),
                          const SizedBox(height: 2),
                          CapsLabel(
                            _tabs[i].$2,
                            color: i == shell.currentIndex ? c.ink : c.inkMuted,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// The last placeholder retired with the Overview: every tab is now a real
// screen, and each carries its own empty state in the product's voice.
