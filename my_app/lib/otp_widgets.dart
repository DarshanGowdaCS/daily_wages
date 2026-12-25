import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'account_api.dart';
import 'account_ui.dart';
import 'app_state.dart';
import 'sms_code_listener.dart';
import 'theme.dart';

/// Digit boxes backed by one invisible text field, so paste and autofill work.
class OtpBoxes extends StatelessWidget {
  const OtpBoxes({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.enabled,
    this.length = 4,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final int length;

  @override
  Widget build(BuildContext context) {
    final digits = controller.text;
    return Stack(
      children: [
        Row(
          spacing: 8,
          children: [
            for (var i = 0; i < length; i++)
              Expanded(
                child: Container(
                  height: 60,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: enabled && i == digits.length
                          ? context.accent
                          : const Color(0xFFD1D5DB),
                      width: 2,
                    ),
                  ),
                  child: Text(
                    i < digits.length ? digits[i] : '_',
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
          ],
        ),
        Positioned.fill(
          child: Opacity(
            opacity: 0,
            child: TextField(
              key: const Key('otp_field'),
              controller: controller,
              focusNode: focusNode,
              enabled: enabled,
              keyboardType: TextInputType.number,
              autofillHints: const [AutofillHints.oneTimeCode],
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(length),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Code entry for a server-issued [OtpChallenge]: countdowns for resend and
/// expiry, attempt lock-out, and clear error messages. Checking the code is
/// left to the server through [onVerify].
class OtpPanel extends StatefulWidget {
  const OtpPanel({
    super.key,
    required this.title,
    required this.challenge,
    required this.onVerify,
    required this.onResend,
    this.autoSubmit = false,
    this.autofocus = false,
  });

  final String title;
  final OtpChallenge challenge;

  /// Verify as soon as the last digit is in, without pressing the button.
  final bool autoSubmit;

  /// Open the keyboard when the panel appears.
  final bool autofocus;

  /// Throws [AccountApiException] when the code is rejected.
  final Future<void> Function(String otp) onVerify;
  final Future<OtpChallenge> Function(String challengeId) onResend;

  @override
  State<OtpPanel> createState() => _OtpPanelState();
}

class _OtpPanelState extends State<OtpPanel> {
  final _otp = TextEditingController();
  final _focus = FocusNode();
  late OtpChallenge _challenge;
  int _resendSecs = 0;
  int _expirySecs = 0;
  bool _busy = false;
  bool _locked = false;
  String? _error;
  Timer? _timer;
  StreamSubscription<String>? _sms;

  @override
  void initState() {
    super.initState();
    _sms = smsCodeListener.start().listen(_onSms);
    _otp.addListener(() {
      setState(() {});
      // `_busy` blocks a second submit while the first one is in flight.
      final length = context.app.otpLength;
      if (widget.autoSubmit &&
          _otp.text.length == length &&
          !_busy &&
          !_locked &&
          !_expired) {
        _verify();
      }
    });
    _start(widget.challenge);
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _sms?.cancel();
    smsCodeListener.stop();
    _timer?.cancel();
    _otp.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _start(OtpChallenge c) {
    final now = DateTime.now();
    _challenge = c;
    _resendSecs = _secondsUntil(c.resendAvailableAt, now);
    _expirySecs = _secondsUntil(c.expiresAt, now);
    _schedule();
  }

  static int _secondsUntil(DateTime t, DateTime now) {
    final ms = t.difference(now).inMilliseconds;
    return ms <= 0 ? 0 : (ms / 1000).ceil();
  }

  void _schedule() {
    _timer?.cancel();
    if (_resendSecs <= 0 && _expirySecs <= 0) return;
    _timer = Timer(const Duration(seconds: 1), () {
      if (!mounted) return;
      setState(() {
        if (_resendSecs > 0) _resendSecs--;
        if (_expirySecs > 0) _expirySecs--;
      });
      _schedule();
    });
  }

  bool get _expired => _expirySecs <= 0;

  /// A code read from the SMS fills the boxes; the usual listener then
  /// submits it once, the same as a typed code.
  void _onSms(String code) {
    if (!mounted || _busy || _locked || _expired) return;
    if (code.length != context.app.otpLength) return;
    _otp.text = code;
  }

  Future<void> _verify() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onVerify(_otp.text);
      if (mounted) setState(() => _busy = false);
    } on Object catch (e) {
      if (!mounted) return;
      final message = handleAccountError(context, e);
      if (message == null) return;
      setState(() {
        _busy = false;
        _otp.clear();
        _error = message;
        if (e is AccountApiException) {
          if (e.error == AccountError.tooManyAttempts) _locked = true;
          if (e.error == AccountError.otpExpired) _expirySecs = 0;
        }
      });
    }
  }

  Future<void> _resend() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final next = await widget.onResend(_challenge.id);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _locked = false;
        _otp.clear();
        _start(next);
      });
    } on Object catch (e) {
      if (!mounted) return;
      final message = handleAccountError(context, e);
      if (message == null) return;
      setState(() {
        _busy = false;
        _error = message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final length = context.app.otpLength;
    final canVerify =
        !_busy && !_locked && !_expired && _otp.text.length == length;
    final canResend = !_busy && _resendSecs <= 0;
    final expiredNote = _expired && _error == null && !_locked
        ? context.tr('err_otp_expired')
        : null;
    final message = _error ?? expiredNote;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            widget.title,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: kText,
            ),
          ),
        ),
        const SizedBox(height: kSpaceS),
        Text(
          '${context.tr('code_sent_to')} ${_challenge.maskedDestination}',
          style: const TextStyle(fontSize: 15, color: kMuted),
        ),
        const SizedBox(height: kSpaceL),
        OtpBoxes(
          controller: _otp,
          focusNode: _focus,
          enabled: !_busy && !_locked && !_expired,
          length: length,
        ),
        if (message != null) ...[
          const SizedBox(height: kSpaceS),
          Semantics(
            liveRegion: true,
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 14,
                color: kRed,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
        const SizedBox(height: kSpaceL),
        ActionButton(
          label: context.tr('verify'),
          loading: _busy,
          onPressed: canVerify ? _verify : null,
        ),
        const SizedBox(height: kSpaceS),
        TextButton(
          onPressed: canResend ? _resend : null,
          child: Text(
            _resendSecs > 0
                ? '${context.tr('resend_in')} ${_resendSecs}s'
                : context.tr('resend'),
          ),
        ),
      ],
    );
  }
}
