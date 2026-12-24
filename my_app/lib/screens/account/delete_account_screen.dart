import 'package:material_ui/material_ui.dart';

import '../../account_api.dart';
import '../../account_ui.dart';
import '../../app_state.dart';
import '../../models.dart';
import '../../otp_widgets.dart';
import '../../theme.dart';
import '../../widgets.dart';
import '../role_page.dart';

enum _Phase { info, verify, confirm, result }

/// Account deletion in steps: explain, verify with a code, confirm, then show
/// what the server really answered. It never says the account is deleted
/// unless the server reports [DeletionStatus.completed].
class DeleteAccountScreen extends StatefulWidget {
  const DeleteAccountScreen({super.key});

  @override
  State<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends State<DeleteAccountScreen> {
  _Phase _phase = _Phase.info;
  OtpChallenge? _challenge;
  String? _token;
  DeletionReceipt? _receipt;
  bool _busy = false;
  String? _error;

  Future<void> _start() async {
    final api = context.app.accountApi;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final challenge = await api.startDeletionVerification();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _challenge = challenge;
        _phase = _Phase.verify;
      });
    } on Object catch (e) {
      _fail(e);
    }
  }

  Future<void> _verify(String otp) async {
    final token = await context.app.accountApi.verifyDeletionOtp(
      challengeId: _challenge!.id,
      otp: otp,
    );
    if (!mounted) return;
    setState(() {
      _token = token;
      _error = null;
      _phase = _Phase.confirm;
    });
  }

  Future<void> _delete() async {
    final api = context.app.accountApi;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final receipt = await api.requestDeletion(reauthToken: _token!);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _receipt = receipt;
        _token = null;
        _phase = _Phase.result;
      });
    } on Object catch (e) {
      _fail(e);
    }
  }

  void _fail(Object e) {
    if (!mounted) return;
    final message = handleAccountError(context, e);
    if (message == null) return;
    setState(() {
      _busy = false;
      _error = message;
    });
  }

  void _finish() {
    context.app.signOut();
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const RolePage()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final Widget body = switch (_phase) {
      _Phase.info => _Info(
        role: app.role,
        busy: _busy,
        error: _error,
        onContinue: _start,
      ),
      _Phase.verify => OtpPanel(
        key: ValueKey(_challenge!.id),
        title: context.tr('da_verify_h'),
        challenge: _challenge!,
        onVerify: _verify,
        onResend: app.accountApi.resendOtp,
      ),
      _Phase.confirm => _Confirm(
        busy: _busy,
        error: _error,
        onDelete: _delete,
        onCancel: () => setState(() {
          _token = null;
          _error = null;
          _phase = _Phase.info;
        }),
      ),
      _Phase.result => _Result(receipt: _receipt!, onDone: _finish),
    };
    return PopScope(
      canPop: _phase != _Phase.result,
      child: AccountScaffold(title: context.tr('delete_account'), child: body),
    );
  }
}

class _Info extends StatelessWidget {
  const _Info({
    required this.role,
    required this.busy,
    required this.error,
    required this.onContinue,
  });

  final UserRole? role;
  final bool busy;
  final String? error;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final business = role == UserRole.business;
    final categories = [
      'da_cat_profile',
      'da_cat_photo',
      'da_cat_phone',
      if (business) 'da_cat_sub',
      if (!business) ...['da_cat_skills', 'da_cat_avail'],
      'da_cat_other',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.tr('da_intro'),
          style: const TextStyle(fontSize: 16, height: 1.4, color: kText),
        ),
        const SizedBox(height: kSpaceL),
        _Heading(context.tr('da_affects_h')),
        for (final k in categories)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 3),
                  child: Icon(Icons.circle, size: 6, color: kMuted),
                ),
                const SizedBox(width: kSpaceS),
                Expanded(
                  child: Text(
                    context.tr(k),
                    style: const TextStyle(fontSize: 15, color: kText),
                  ),
                ),
              ],
            ),
          ),
        if (business) ...[
          const SizedBox(height: kSpaceM),
          Text(
            context.tr('da_sub_disclosure'),
            style: const TextStyle(fontSize: 15, height: 1.4, color: kText),
          ),
        ],
        const SizedBox(height: kSpaceL),
        _Heading(context.tr('da_retain_h')),
        const SizedBox(height: 6),
        Text(
          context.tr('da_retain'),
          style: const TextStyle(fontSize: 15, height: 1.4, color: kText),
        ),
        const SizedBox(height: kSpaceM),
        Text(
          context.tr('da_timing'),
          style: const TextStyle(fontSize: 14, height: 1.4, color: kMuted),
        ),
        const SizedBox(height: kSpaceM),
        Text(
          context.tr('da_verify_info'),
          style: const TextStyle(fontSize: 14, height: 1.4, color: kMuted),
        ),
        if (error != null) _ErrorText(error!),
        const SizedBox(height: kSpaceL),
        ActionButton(
          label: context.tr('continue_btn'),
          loading: busy,
          onPressed: onContinue,
        ),
        const SizedBox(height: kSpaceS),
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: Text(context.tr('cancel')),
        ),
      ],
    );
  }
}

class _Confirm extends StatelessWidget {
  const _Confirm({
    required this.busy,
    required this.error,
    required this.onDelete,
    required this.onCancel,
  });

  final bool busy;
  final String? error;
  final VoidCallback onDelete;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: kSpaceM),
        const Icon(Icons.warning_amber_rounded, size: 56, color: kRed),
        const SizedBox(height: kSpaceM),
        Text(
          context.tr('da_confirm_title'),
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: kText,
          ),
        ),
        const SizedBox(height: kSpaceS),
        Text(
          context.tr('da_confirm_body'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 15, color: kMuted),
        ),
        if (error != null) _ErrorText(error!),
        const SizedBox(height: kSpaceXL),
        ActionButton(
          label: context.tr('delete_account'),
          color: kRed,
          loading: busy,
          onPressed: onDelete,
        ),
        const SizedBox(height: kSpaceS),
        TextButton(
          onPressed: busy ? null : onCancel,
          child: Text(context.tr('cancel')),
        ),
      ],
    );
  }
}

class _Result extends StatelessWidget {
  const _Result({required this.receipt, required this.onDone});

  final DeletionReceipt receipt;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final completed = receipt.status == DeletionStatus.completed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: kSpaceL),
        Icon(
          completed ? Icons.check_circle : Icons.hourglass_top_rounded,
          size: 72,
          color: completed ? kGreenDark : kBlue,
        ),
        const SizedBox(height: kSpaceM),
        Semantics(
          liveRegion: true,
          child: Text(
            context.tr(completed ? 'da_completed' : 'da_received'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: kText,
            ),
          ),
        ),
        if (receipt.reference != null) ...[
          const SizedBox(height: kSpaceS),
          SelectableText(
            '${context.tr('reference')}: ${receipt.reference}',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15, color: kMuted),
          ),
        ],
        const SizedBox(height: kSpaceM),
        Text(
          context.tr('da_signed_out'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 14, color: kMuted),
        ),
        const SizedBox(height: kSpaceXL),
        ActionButton(label: context.tr('done'), onPressed: onDone),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w800,
          color: kText,
        ),
      ),
    );
  }
}

class _ErrorText extends StatelessWidget {
  const _ErrorText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: kSpaceM),
      child: Semantics(
        liveRegion: true,
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 14,
            color: kRed,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// Entry point for screens that are not redesigned (business profile).
class DeleteAccountSection extends StatelessWidget {
  const DeleteAccountSection({super.key});

  @override
  Widget build(BuildContext context) {
    return BigButton(
      label: context.tr('delete_account'),
      color: kRed,
      outlined: true,
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const DeleteAccountScreen()),
      ),
    );
  }
}
