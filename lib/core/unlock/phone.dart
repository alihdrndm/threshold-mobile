import 'package:flutter/services.dart';

/// The phone itself, as far as the ritual needs it: the power to put the
/// screen back to sleep, and the two errands worth walking out for.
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

  /// Put the screen to sleep. False when nothing is granted — the app
  /// goes home instead, which is honest rather than silent.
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

  static Future<bool> openDialer() => _ask('openDialer');

  static Future<bool> openWhatsApp() => _ask('openWhatsApp');
}
