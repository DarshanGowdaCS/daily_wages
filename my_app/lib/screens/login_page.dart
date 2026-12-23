import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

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
  String? _phoneError;
  String _otpNote = '';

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
    app.signIn('+91 ${_phone.text}');
    final Widget next = screenAfterLogin(app);
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => next),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final canContinue = _otpSent && _otp.text.length == 4;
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
            onPressed: _phoneValid && !_otpSent ? _sendOtp : null,
          ),
          if (_otpSent) ...[
            const SizedBox(height: 4),
            SmallText(context.tr('enter_code'), center: true),
            OtpBoxes(controller: _otp, focusNode: _otpFocus, enabled: true),
            if (_otpNote.isNotEmpty) SmallText(_otpNote, center: true),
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
