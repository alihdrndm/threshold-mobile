import 'package:flutter/services.dart';

/// The phone itself, as far as the ritual needs it: the power to put the
/// screen back to sleep, and the two apps the user chose to walk out to.
///
/// Same contract as [Doorkeeper]: every call tolerates a missing platform,
/// so tests and non-Android hosts read as "cannot", never as a crash. The
/// launches answer with a bool so a missing app is something the UI can
/// say out loud rather than a tap that does nothing.
abstract final class Phone {
  static const _channel = MethodChannel('threshold/unlock');

  static Future<bool> _ask(String method) async {
    try {
      return await _channel.invokeMethod<bool>(method) ?? false;
    } on Object {
      return false;
    }
  }

  /// Is the accessibility shortcut connected — can Threshold lock the
  /// screen the way the power button does?
  ///
  /// Live, not remembered: the answer is a bound service reference on the
  /// other side, so a grant the user revoked in Settings reads as false
  /// the moment they revoke it.
  static Future<bool> canLock() => _ask('canLock');

  /// Open the phone's accessibility settings, where the shortcut lives.
  static Future<bool> openLockSettings() => _ask('openLockSettings');

  /// Put the screen to sleep. False when nothing is granted — and then
  /// nothing else happens either: the threshold stays up and says why.
  static Future<bool> lockNow() => _ask('lockNow');

  /// A threshold is on screen: going home must bring it straight back.
  static Future<void> standUp() => _tell('standUp');

  /// The threshold is finished with, by whichever of its exits. Anything
  /// that leaves now is the user leaving on their own terms.
  static Future<void> standDown() => _tell('standDown');

  static Future<void> _tell(String method) async {
    try {
      await _channel.invokeMethod<void>(method);
    } on Object {
      // No platform, nothing standing.
    }
  }

  /// Walk out to [package] — and only to it. Until the screen goes dark,
  /// any other app coming forward brings the threshold back.
  static Future<bool> openErrand(String package) async {
    try {
      return await _channel.invokeMethod<bool>('openErrand', package) ??
          false;
    } on Object {
      return false;
    }
  }

  /// Open the check-in at [at], over whatever is in front. One alarm only:
  /// scheduling again moves it.
  static Future<void> scheduleCheckin(DateTime at) async {
    try {
      await _channel.invokeMethod<void>(
          'scheduleCheckin', at.millisecondsSinceEpoch);
    } on Object {
      // No platform: the check-in still opens on the next app open.
    }
  }

  static Future<void> cancelCheckin() => _tell('cancelCheckin');

  /// Step out of the way: back to the app that was in front before.
  static Future<void> goBack() => _tell('goBack');

  /// A corner's face: label and icon, or null when the app is not there.
  static Future<AppInfo?> appInfo(String package) async {
    try {
      final m = await _channel.invokeMapMethod<String, Object?>(
          'appInfo', package);
      return m == null ? null : AppInfo._(m);
    } on Object {
      return null;
    }
  }

  /// Every app with a launcher icon, by label; icons via [appInfo].
  static Future<List<AppInfo>> listApps() async {
    try {
      final list = await _channel.invokeListMethod<Map>('listApps');
      return [
        for (final m in list ?? const <Map>[])
          AppInfo._(m.cast<String, Object?>()),
      ];
    } on Object {
      return const [];
    }
  }
}

class AppInfo {
  AppInfo._(Map<String, Object?> m)
      : package = m['package']! as String,
        label = m['label']! as String,
        icon = m['icon'] as Uint8List?;

  final String package;
  final String label;
  final Uint8List? icon;
}
