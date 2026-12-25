import 'package:material_ui/material_ui.dart';

import '../account_api.dart';
import '../app_state.dart';
import '../location_gate.dart';
import '../models.dart';
import '../otp_widgets.dart';
import '../theme.dart';
import 'login_page.dart' show demoChallenge;
import 'session.dart';

/// Code entry after the number. Checking, expiry, resend cooldown and attempt
/// limits are the server's; [OtpPanel] shows them. Submits by itself once the
/// last digit is in.
class OtpPage extends StatefulWidget {
  const OtpPage({super.key, required this.phone, required this.challenge});

  /// The 10 digits typed on the previous screen.
  final String phone;
  final OtpChallenge challenge;

  @override
  State<OtpPage> createState() => _OtpPageState();
}

class _OtpPageState extends State<OtpPage> {
  late OtpChallenge _challenge = widget.challenge;

  // The server stores the five languages it has translations for.
  static String? _serverLanguage(AppLanguage language) => switch (language) {
    AppLanguage.english => 'en',
    AppLanguage.hindi => 'hi',
    AppLanguage.kannada => 'kn',
    AppLanguage.tamil => 'ta',
    AppLanguage.telugu => 'te',
    _ => null,
  };

  Future<void> _verify(String code) async {
    final app = context.app;
    final api = app.authApi;
    if (api == null) {
      // Offline demo: any code is accepted and a demo profile is used.
      app.signIn('+91 ${widget.phone}');
    } else {
      final session = await api.verifyCode(
        challengeId: _challenge.id,
        code: code,
        language: _serverLanguage(app.language),
      );
      await app.signInWithSession(session);
      if (app.role == UserRole.worker) {
        // Best effort: the worker can still use the app and retry later.
        try {
          await app.loadWorkerProfile();
          final fix = await locationAccess.currentFix();
          await app.publishWorkerLocation(fix.latitude, fix.longitude);
        } on Object {
          // Nothing to show: the home screen loads what it can.
        }
      }
    }
    if (!mounted) return;
    final Widget next = screenAfterLogin(app);
    await Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => next),
      (route) => false,
    );
  }

  Future<OtpChallenge> _resend(String previousId) async {
    final app = context.app;
    final api = app.authApi;
    final role = app.role;
    if (api == null || role == null) {
      return _challenge = demoChallenge(widget.phone);
    }
    return _challenge = await api.requestCode(widget.phone, role);
  }

  @override
  Widget build(BuildContext context) {
    final demo = context.app.authApi == null;
    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.transparent),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(kSpaceL, 0, kSpaceL, kSpaceL),
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OtpPanel(
                  title: context.tr('ob_otp_title'),
                  challenge: _challenge,
                  autoSubmit: true,
                  autofocus: true,
                  onVerify: _verify,
                  onResend: _resend,
                ),
                if (demo)
                  const Padding(
                    padding: EdgeInsets.only(top: kSpaceS),
                    child: Text(
                      'Demo: enter any 4 digits',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: kMuted),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
