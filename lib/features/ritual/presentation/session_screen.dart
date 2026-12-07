import 'dart:async';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/db/app_database.dart';
import '../../../core/theme/theme.dart';
import '../../../core/unlock/phone.dart';
import '../../../core/widgets/pressable_scale.dart';
import '../../tasks/presentation/providers.dart';
import 'ritual_providers.dart';

/// What an unlock meets while a session is running: not the ritual again —
/// the commitment is already made — but the commitment itself, in your own
/// words, with the time it has left.
///
/// The one moving thing is the hairline under it, emptying as the session
/// does. Everything else holds still: this screen exists to send you back,
/// not to be looked at.
class SessionScreen extends ConsumerStatefulWidget {
  const SessionScreen({super.key});

  @override
  ConsumerState<SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends ConsumerState<SessionScreen> {
  late final theme = ritualThemeFor(DateTime.now());

  SessionRow? _session;
  String? _intention;
  String? _ifThen;
  Timer? _tick;
  DateTime _now = DateTime.now();

  static const _ink = Color(0xFFE8E9EB);
  static const _inkMuted = Color(0xFF8B8F96);

  @override
  void initState() {
    super.initState();
    Future(() async {
      final session =
          await ref.read(ritualRepositoryProvider).runningSession();
      if (!mounted) return;
      if (session == null) {
        context.pop();
        return;
      }
      final rows = await ref.read(databaseProvider).customSelect(
        'SELECT text, if_then FROM intentions WHERE id = ?',
        variables: [Variable.withInt(session.intentionId)],
      ).get();
      if (!mounted) return;
      setState(() {
        _session = session;
        _intention = rows.isEmpty ? null : rows.first.read<String?>('text');
        _ifThen = rows.isEmpty ? null : rows.first.read<String?>('if_then');
      });
      _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    });
  }

  void _onTick() {
    if (!mounted) return;
    setState(() => _now = DateTime.now());
    // Time's up while you were reading: make way for the check-in, which
    // the app opens as soon as this screen is gone.
    if (_left <= Duration.zero) {
      _tick?.cancel();
      context.pop();
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  DateTime get _ends =>
      DateTime.fromMillisecondsSinceEpoch(_session!.endsTs * 1000);

  Duration get _left => _ends.difference(_now);

  /// Back to whatever you were working in before the phone went dark.
  Future<void> _backToIt() async {
    await Phone.goBack();
    if (mounted) context.pop();
  }

  /// Ending early is an answer, not an abandonment: the check-in follows.
  Future<void> _end() async {
    await ref.read(ritualRepositoryProvider).endEarly(_session!.id);
    if (mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    return PopScope(
      // Same rule as the ritual: the back gesture is not an answer.
      canPop: false,
      child: Scaffold(
        backgroundColor: theme.surface,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxl),
            child: session == null ? const SizedBox.shrink() : _body(session),
          ),
        ),
      ),
    );
  }

  Widget _body(SessionRow session) {
    final subject = session.taskTitle ?? _intention;
    final total = session.durationMin * 60;
    final left = _left.inSeconds.clamp(0, total);
    final minutesLeft = (left / 60).ceil();
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          subject == null || subject.isEmpty
              ? 'You’re in a session.'
              : 'You’re here to\n$subject.',
          style: AppTypography.headline.copyWith(
            color: _ink,
            fontWeight: FontWeight.w300,
            fontSize: 26,
            height: 1.3,
          ),
        ),
        if (_ifThen != null && _ifThen!.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          Text(
            'If you drift: $_ifThen.',
            style: AppTypography.body.copyWith(color: _inkMuted, height: 1.5),
          ),
        ],
        const SizedBox(height: AppSpacing.xxl),
        _Hairline(
          fraction: total == 0 ? 0 : left / total,
          accent: theme.accent,
          track: theme.glow,
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          minutesLeft == 1
              ? '1 minute left of ${session.durationMin}'
              : '$minutesLeft minutes left of ${session.durationMin}',
          style: AppTypography.caption.copyWith(
            color: _inkMuted,
            fontFeatures: AppTypography.tabular,
          ),
        ),
        const SizedBox(height: AppSpacing.xxl * 2),
        PressableScale(
          onPressed: _backToIt,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            decoration: BoxDecoration(
              color: theme.accent.withValues(alpha: 0.16),
              border: Border.all(color: theme.accent),
              borderRadius: BorderRadius.circular(AppRadii.full),
            ),
            child: Text(
              'Back to it',
              textAlign: TextAlign.center,
              style: AppTypography.body.copyWith(color: _ink),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Center(
          child: PressableScale.builder(
            onPressed: _end,
            semanticLabel: 'End the session now and check in',
            builder: (context, pressed) => Padding(
              padding: const EdgeInsets.symmetric(
                vertical: 11,
                horizontal: AppSpacing.lg,
              ),
              child: AnimatedDefaultTextStyle(
                duration: AppDurations.base,
                curve: Curves.ease,
                style: AppTypography.labelCaps(size: 11)
                    .copyWith(color: pressed ? theme.accent : _inkMuted),
                child: const Text('END SESSION'),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The session's remaining time as a line that empties. Each second's step
/// is eased over the second itself, so it reads as a drain, not a tick.
class _Hairline extends StatelessWidget {
  const _Hairline({
    required this.fraction,
    required this.accent,
    required this.track,
  });

  final double fraction;
  final Color accent;
  final Color track;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Container(
      height: 2,
      decoration: BoxDecoration(
        color: track,
        borderRadius: BorderRadius.circular(1),
      ),
      alignment: Alignment.centerLeft,
      child: AnimatedFractionallySizedBox(
        duration: still ? Duration.zero : const Duration(seconds: 1),
        widthFactor: fraction.clamp(0.0, 1.0),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: accent,
            borderRadius: BorderRadius.circular(1),
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}
