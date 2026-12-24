import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../account_api.dart';
import '../account_ui.dart';
import '../app_state.dart';
import '../location_gate.dart';
import '../models.dart';
import '../otp_widgets.dart';
import '../theme.dart';
import '../widgets.dart';
import 'session.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _phone = TextEditingController();
  final _otp = TextEditingController();
  final _otpFocus = FocusNode();
  bool _otpSent = false;
  bool _busy = false;
  String? _challengeId;
  String? _phoneError;
  String _otpNote = '';
  bool _noteIsError = false;

  // The offline demo accepts any 4 digits; the server sends 6.
  int get _codeLength => context.app.otpLength;

  @override
  void initState() {
    super.initState();
    _otp.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _phone.dispose();
    _otp.dispose();
    _otpFocus.dispose();
    super.dispose();
  }

  bool get _phoneValid => _phone.text.length == 10;

  void _sendOtp() {
    if (!_phoneValid) {
      setState(() => _phoneError = 'Enter a valid 10-digit mobile number');
      return;
    }
    if (context.app.authApi != null) {
      _requestServerCode();
      return;
    }
    setState(() {
      _phoneError = null;
      _otpSent = true;
      _otpNote = '📩 Code sent. Demo: enter any 4 digits';
    });
    // The OTP field is only built after setState, so focus it next frame.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _otpFocus.requestFocus(),
    );
  }

  Future<void> _requestServerCode() async {
    final app = context.app;
    final role = app.role;
    if (role == null) return;
    setState(() {
      _busy = true;
      _phoneError = null;
    });
    try {
      final challenge = await app.authApi!.requestCode(_phone.text, role);
      if (!mounted) return;
      setState(() {
        _challengeId = challenge.id;
        _otpSent = true;
        _noteIsError = false;
        _otpNote = '📩 ${challenge.maskedDestination}';
      });
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _otpFocus.requestFocus(),
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _phoneError = accountErrorText(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyServerCode() async {
    final app = context.app;
    final id = _challengeId;
    if (id == null) return;
    setState(() {
      _busy = true;
      _otpNote = '';
    });
    try {
      final session = await app.authApi!.verifyCode(
        challengeId: id,
        code: _otp.text,
        language: _serverLanguage(app.language),
      );
      await app.signInWithSession(session);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _noteIsError = true;
        _otpNote = accountErrorText(context, e);
        if (e is AccountApiException && e.error != AccountError.invalidOtp) {
          _otp.clear();
        }
      });
      return;
    }
    if (app.role == UserRole.worker) {
      // Best effort: the worker can still use the app and retry from the profile.
      try {
        await app.loadWorkerProfile();
        final fix = await locationAccess.currentFix();
        await app.publishWorkerLocation(fix.latitude, fix.longitude);
      } on Object {
        // Nothing to show: the home screen loads what it can.
      }
    }
    if (!mounted) return;
    final Widget next = screenAfterLogin(app);
    await Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => next),
      (route) => false,
    );
  }

  // The server stores the five languages it has translations for.
  static String? _serverLanguage(AppLanguage language) => switch (language) {
    AppLanguage.english => 'en',
    AppLanguage.hindi => 'hi',
    AppLanguage.kannada => 'kn',
    AppLanguage.tamil => 'ta',
    AppLanguage.telugu => 'te',
    _ => null,
  };

  void _voiceOtp() {
    if (!_phoneValid) {
      setState(() => _phoneError = 'Enter a valid 10-digit mobile number');
      return;
    }
    setState(() {
      _phoneError = null;
      _otpSent = true;
      _otpNote = '📞 You will get a call with the code. Demo: any 4 digits';
    });
  }

  Future<void> _continue() async {
    // Businesses are asked for their area later, only when they look for
    // workers.
    if (context.app.role != UserRole.business &&
        (!await ensureLocationOn(context) || !mounted)) {
      return;
    }
    final app = context.app;
    if (app.authApi != null) {
      await _verifyServerCode();
      return;
    }
    app.signIn('+91 ${_phone.text}');
    final Widget next = screenAfterLogin(app);
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => next),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final canContinue = _otpSent && _otp.text.length == _codeLength && !_busy;
    return Scaffold(
      appBar: topBar(context, '📞 ${context.tr('your_mobile')}'),
      body: ScreenBody(
        bottom: BigButton(
          label: '✔ ${context.tr('continue')}',
          onPressed: canContinue ? _continue : null,
        ),
        children: [
          const Center(child: Text('📱', style: TextStyle(fontSize: 60))),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            enabled: !_otpSent,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(10),
            ],
            onChanged: (_) => setState(() => _phoneError = null),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            decoration: InputDecoration(
              prefixText: '+91  ',
              hintText: '98765 43210',
              errorText: _phoneError,
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.all(16),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(4),
                borderSide: const BorderSide(color: Color(0xFF8C8C8C)),
              ),
              suffixIcon: _otpSent
                  ? IconButton(
                      tooltip: 'Change number',
                      icon: const Icon(Icons.edit),
                      onPressed: () => setState(() {
                        _otpSent = false;
                        _otp.clear();
                      }),
                    )
                  : null,
            ),
          ),
          BigButton(
            label: '📩 ${context.tr('send_otp')}',
            onPressed: _phoneValid && !_otpSent && !_busy ? _sendOtp : null,
          ),
          if (_otpSent) ...[
            const SizedBox(height: 4),
            SmallText(
              context.tr(
                context.app.authApi == null ? 'enter_code' : 'enter_code_6',
              ),
              center: true,
            ),
            OtpBoxes(
              controller: _otp,
              focusNode: _otpFocus,
              enabled: !_busy,
              length: _codeLength,
            ),
            if (_otpNote.isNotEmpty)
              _noteIsError
                  ? Text(
                      _otpNote,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xFFB3261E),
                        fontSize: 13,
                      ),
                    )
                  : SmallText(_otpNote, center: true),
            if (context.app.authApi == null)
              GestureDetector(
                onTap: _voiceOtp,
                child: const Text.rich(
                  TextSpan(
                    style: TextStyle(fontSize: 12, color: kMuted),
                    children: [
                      TextSpan(text: 'Code not received? '),
                      TextSpan(
                        text: 'Call me / Voice OTP 📞',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
          ],
        ],
      ),
    );
  }
}
