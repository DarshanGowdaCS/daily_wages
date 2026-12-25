import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../account_api.dart';
import '../account_ui.dart';
import '../app_state.dart';
import '../location_gate.dart';
import '../models.dart';
import '../theme.dart';
import 'otp_page.dart';

/// Mobile number entry, the same for workers and businesses. The code is
/// asked for on the next screen.
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

/// Indian mobile numbers: ten digits starting 6-9, the rule the server uses.
final _validNumber = RegExp(r'^[6-9]\d{9}$');

class _LoginPageState extends State<LoginPage> {
  final _phone = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  bool get _valid => _validNumber.hasMatch(_phone.text);

  Future<void> _continue() async {
    if (_busy || !_valid) return;
    final app = context.app;
    // Workers must turn location on to be found. Businesses are asked for
    // their area later, only when they look for workers. Doing it here means
    // a refusal leaves nothing half-done: no code has been sent yet.
    if (app.role != UserRole.business &&
        (!await ensureLocationOn(context) || !mounted)) {
      return;
    }
    final role = app.role;
    if (role == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = app.authApi;
      final challenge = api != null
          ? await api.requestCode(_phone.text, role)
          : demoChallenge(_phone.text);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => OtpPage(phone: _phone.text, challenge: challenge),
        ),
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _error = accountErrorText(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.transparent),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(kSpaceL, 0, kSpaceL, kSpaceL),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  context.tr('ob_phone_title'),
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    color: kText,
                  ),
                ),
              ),
              const SizedBox(height: kSpaceS),
              Text(
                context.tr('ob_phone_help'),
                style: const TextStyle(fontSize: 15, color: kMuted),
              ),
              const SizedBox(height: kSpaceL),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Fixed: the server only registers Indian numbers.
                  Semantics(
                    label: 'Country code +91',
                    excludeSemantics: true,
                    child: Container(
                      key: const Key('country_code'),
                      height: 60,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: kBorder),
                      ),
                      child: const Text(
                        '+91',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: kText,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      key: const Key('phone_field'),
                      controller: _phone,
                      autofocus: true,
                      enabled: !_busy,
                      keyboardType: TextInputType.phone,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [
                        AutofillHints.telephoneNumberNational,
                      ],
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(10),
                      ],
                      onChanged: (_) => setState(() => _error = null),
                      onSubmitted: (_) => _continue(),
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.5,
                      ),
                      decoration: InputDecoration(
                        hintText: context.tr('ob_phone_hint'),
                        hintStyle: const TextStyle(
                          fontSize: 16,
                          letterSpacing: 0,
                          fontWeight: FontWeight.w400,
                        ),
                        errorText: _error,
                        errorMaxLines: 3,
                        filled: true,
                        fillColor: Colors.white,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 18,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: kBorder),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (_phone.text.length == 10 && !_valid && _error == null)
                Padding(
                  padding: const EdgeInsets.only(top: kSpaceS),
                  child: Text(
                    context.tr('ob_phone_invalid'),
                    style: const TextStyle(
                      fontSize: 14,
                      color: kRed,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              const SizedBox(height: kSpaceL),
              ActionButton(
                label: context.tr('ob_continue'),
                loading: _busy,
                onPressed: _valid ? _continue : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Offline demo only: there is no server to send a code, so any 4 digits work.
OtpChallenge demoChallenge(String phone) {
  final now = DateTime.now();
  return OtpChallenge(
    id: 'demo',
    maskedDestination: '+91 ******${phone.substring(phone.length - 4)}',
    expiresAt: now.add(const Duration(minutes: 5)),
    resendAvailableAt: now.add(const Duration(seconds: 30)),
  );
}
