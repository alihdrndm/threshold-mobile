/// How long a change that gives the phone back has to wait.
const kLoosenDelay = Duration(hours: 24);

/// A setting that tightens at once and loosens only after [kLoosenDelay].
///
/// The rule behind every control that guards the threshold: the version of
/// you in the settings screen can always make the door stricter, but making
/// it looser is a decision tomorrow's you has to live with first. A change
/// waiting out its delay can be cancelled at any time — cancelling is never
/// looser than waiting.
///
/// Stored as three settings rows: `key` holds the value in force,
/// `key.pending` the value on its way, `key.at` when it lands (epoch ms).
/// An empty string means "none", because the settings table has no delete.
class DelayedSetting {
  const DelayedSetting(
    this.key, {
    required this.initial,
    required this.isStricter,
  });

  final String key;
  final String initial;

  /// True when [to] gives away nothing [from] withheld. Equal counts as
  /// stricter, so a no-op never starts a wait.
  final bool Function(String from, String to) isStricter;

  String get _pendingKey => '$key.pending';
  String get _atKey => '$key.at';

  /// The value in force at [now]: a pending change counts once it is due.
  String current(Map<String, String> s, DateTime now) =>
      _due(s, now) ?? _stored(s);

  /// The change still waiting at [now], if any.
  ({String value, DateTime at})? pending(Map<String, String> s, DateTime now) {
    final value = s[_pendingKey] ?? '';
    final at = int.tryParse(s[_atKey] ?? '');
    if (value.isEmpty || at == null) return null;
    final when = DateTime.fromMillisecondsSinceEpoch(at);
    return when.isAfter(now) ? (value: value, at: when) : null;
  }

  /// The rows to write to ask for [next]. Stricter lands now and drops any
  /// pending change; looser waits out the delay from [now].
  Map<String, String> request(
    Map<String, String> s,
    String next,
    DateTime now,
  ) {
    final from = current(s, now);
    if (isStricter(from, next)) {
      return {key: next, _pendingKey: '', _atKey: ''};
    }
    return {
      key: from,
      _pendingKey: next,
      _atKey: '${now.add(kLoosenDelay).millisecondsSinceEpoch}',
    };
  }

  /// The rows to write to drop a waiting change.
  Map<String, String> cancel(Map<String, String> s, DateTime now) =>
      {key: current(s, now), _pendingKey: '', _atKey: ''};

  String _stored(Map<String, String> s) {
    final v = s[key];
    return v == null || v.isEmpty ? initial : v;
  }

  String? _due(Map<String, String> s, DateTime now) {
    final value = s[_pendingKey] ?? '';
    final at = int.tryParse(s[_atKey] ?? '');
    if (value.isEmpty || at == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(at).isAfter(now) ? null : value;
  }
}

/// The master switch. Closing the door gives the phone back; opening it
/// never does.
final doorSetting = DelayedSetting(
  'door',
  initial: 'open',
  isStricter: (from, to) => to == 'open' || from == to,
);

/// The ritual's shortcut exits: `on|pkg1,pkg2` or `off|pkg1,pkg2`.
///
/// The slots are remembered while the switch is off, so switching back on
/// restores them. `dialer` stands for whatever the phone's default dialer
/// is, which is what the Call corner always meant.
class ErrandApps {
  const ErrandApps({required this.on, required this.slots});

  final bool on;

  /// Exactly two, in corner order (left, right); an empty slot is ''.
  final List<String> slots;

  static const initial = 'on|dialer,com.whatsapp';

  factory ErrandApps.parse(String raw) {
    final bar = raw.indexOf('|');
    final on = bar > 0 && raw.substring(0, bar) == 'on';
    final apps = (bar < 0 ? '' : raw.substring(bar + 1)).split(',');
    return ErrandApps(
      on: on,
      slots: [apps.isNotEmpty ? apps[0] : '', apps.length > 1 ? apps[1] : ''],
    );
  }

  String encode() => '${on ? 'on' : 'off'}|${slots.join(',')}';

  /// What the ritual actually lets you walk out to.
  Set<String> get reachable =>
      on ? {for (final s in slots) if (s.isNotEmpty) s} : const {};

  ErrandApps copyWith({bool? on, int? slot, String? app}) {
    final next = [...slots];
    if (slot != null) next[slot] = app ?? '';
    return ErrandApps(on: on ?? this.on, slots: next);
  }
}

/// Switching shortcuts off, or narrowing them, is instant. Switching them
/// on, or swapping in an app that was not reachable, waits — otherwise
/// trading WhatsApp for a browser would be the loophole.
final errandSetting = DelayedSetting(
  'errands',
  initial: ErrandApps.initial,
  isStricter: (from, to) => ErrandApps.parse(to)
      .reachable
      .difference(ErrandApps.parse(from).reachable)
      .isEmpty,
);
