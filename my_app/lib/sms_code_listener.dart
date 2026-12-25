import 'dart:async';
import 'dart:io' show Platform;

import 'package:sms_autofill/sms_autofill.dart';

/// Hears the one-time code from the SMS on Android through Google's SMS
/// Retriever. It needs no SMS permission, but the message must start with
/// `<#>` and end with the app hash (see `OTP_APP_HASH` on the server).
/// Other platforms use the keyboard's own suggestion instead.
abstract class SmsCodeListener {
  const SmsCodeListener();

  /// Starts listening. Each event is the digits found in a matching SMS.
  Stream<String> start();

  Future<void> stop();
}

class AndroidSmsCodeListener extends SmsCodeListener {
  const AndroidSmsCodeListener();

  /// Code screens that are listening; a screen replaced by another must not
  /// switch off the newer one's listener.
  static int _active = 0;

  @override
  Stream<String> start() {
    if (!Platform.isAndroid) return const Stream<String>.empty();
    _active++;
    final controller = StreamController<String>();
    StreamSubscription<String>? sub;
    controller.onCancel = () => sub?.cancel();
    () async {
      try {
        sub = SmsAutoFill().code.listen(controller.add);
        await SmsAutoFill().listenForCode(smsCodeRegexPattern: r'\d{4,8}');
      } on Object {
        // Autofill is a convenience; typing the code still works.
      }
    }();
    return controller.stream;
  }

  @override
  Future<void> stop() async {
    if (!Platform.isAndroid) return;
    if (_active > 0) _active--;
    if (_active > 0) return;
    try {
      await SmsAutoFill().unregisterListener();
    } on Object {
      // Nothing to clean up.
    }
  }
}

/// Replaced in tests.
SmsCodeListener smsCodeListener = const AndroidSmsCodeListener();
