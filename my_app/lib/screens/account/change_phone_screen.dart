import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../account_api.dart';
import '../../account_ui.dart';
import '../../app_state.dart';
import '../../otp_widgets.dart';
import '../../theme.dart';

/// Changes the login number. The server checks every code; this screen only
/// collects the new number and the codes, and shows the result.
class ChangePhoneScreen extends StatefulWidget {
  const ChangePhoneScreen({super.key});

  @override
  State<ChangePhoneScreen> createState() => _ChangePhoneScreenState();
}

class _ChangePhoneScreenState extends State<ChangePhoneScreen> {
  final _number = TextEditingController();
  PhoneChangeStep? _step;
  bool _busy = false;
  bool _done = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _number.addListener(() => setState(() => _error = null));
  }

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  static final _validNumber = RegExp(r'^[6-9]\d{9}$');

  Future<void> _send() async {
    final app = context.app;
    final entered = _number.text;
    if (!_validNumber.hasMatch(entered)) {
      setState(() => _error = context.tr('err_invalid_number'));
      return;
    }
    if (app.phone.replaceAll(RegExp(r'\D'), '').endsWith(entered)) {
      setState(() => _error = context.tr('err_same_number'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final step = await app.accountApi.beginPhoneChange(entered);
      if (mounted) {
        setState(() {
          _busy = false;
          _step = step;
        });
      }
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

  Future<void> _verify(String otp) async {
    final app = context.app;
    final step = _step!;
    final result = await app.accountApi.verifyPhoneChange(
      challengeId: step.challenge.id,
      otp: otp,
    );
    if (!mounted) return;
    final next = result.next;
    if (next != null) {
      setState(() => _step = next);
      return;
    }
    app.setVerifiedPhone(result.verifiedPhone!);
    setState(() {
      _done = true;
      _step = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final Widget body;
    if (_done) {
      body = _Done(phone: app.phone);
    } else if (_step != null) {
      final step = _step!;
      body = OtpPanel(
        key: ValueKey(step.challenge.id),
        title: step.stage == PhoneChangeStage.currentNumber
            ? context.tr('cm_verify_current')
            : context.tr('cm_verify_new'),
        challenge: step.challenge,
        onVerify: _verify,
        onResend: app.accountApi.resendOtp,
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.tr('cm_current'),
            style: const TextStyle(fontSize: 14, color: kMuted),
          ),
          const SizedBox(height: 4),
          Text(
            app.phone,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: kText,
            ),
          ),
          const SizedBox(height: kSpaceL),
          TextField(
            controller: _number,
            enabled: !_busy,
            keyboardType: TextInputType.phone,
            autofillHints: const [AutofillHints.telephoneNumberNational],
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(10),
            ],
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            decoration: InputDecoration(
              labelText: context.tr('cm_new'),
              prefixText: '+91  ',
              errorText: _error,
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.all(16),
            ),
          ),
          const SizedBox(height: kSpaceM),
          Text(
            context.tr('cm_note'),
            style: const TextStyle(fontSize: 14, color: kMuted),
          ),
          const SizedBox(height: kSpaceL),
          ActionButton(
            label: context.tr('send_code'),
            loading: _busy,
            onPressed: _number.text.length == 10 ? _send : null,
          ),
        ],
      );
    }
    return AccountScaffold(title: context.tr('change_mobile'), child: body);
  }
}

class _Done extends StatelessWidget {
  const _Done({required this.phone});

  final String phone;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: kSpaceL),
        const Icon(Icons.check_circle, size: 72, color: kGreenDark),
        const SizedBox(height: kSpaceM),
        Semantics(
          liveRegion: true,
          child: Text(
            context.tr('cm_done'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: kText,
            ),
          ),
        ),
        const SizedBox(height: kSpaceS),
        Text(
          phone,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16, color: kMuted),
        ),
        const SizedBox(height: kSpaceXL),
        ActionButton(
          label: context.tr('done'),
          onPressed: () => Navigator.pop(context),
        ),
      ],
    );
  }
}
