import 'package:material_ui/material_ui.dart';

import '../../account_api.dart';
import '../../account_ui.dart';
import '../../app_state.dart';
import '../../contact_access.dart';
import '../../models.dart';
import '../../theme.dart';
import '../../widgets.dart';
import 'subscription_page.dart';

/// Opens the plans. Completes with `true` when the server confirmed a payment
/// and the user came back.
Future<bool> openSubscription(BuildContext context) async =>
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => const SubscriptionPage(popAfterActivate: true),
      ),
    ) ??
    false;

/// The one action on worker details. The server decides: with an active plan
/// and the worker's consent it returns the number and a sheet shows it; with
/// no active plan the plans open. Nothing is ever dialled automatically.
class ContactButton extends StatefulWidget {
  const ContactButton({super.key, required this.worker});

  final AvailableWorker worker;

  @override
  State<ContactButton> createState() => _ContactButtonState();
}

class _ContactButtonState extends State<ContactButton> {
  bool _busy = false;

  // [retry] is set when the user comes back from buying a plan: the worker they
  // chose is asked about again, so the purchase does not lose their place.
  Future<void> _contact({bool retry = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final ContactAccessResult result;
    try {
      result = await context.app.contactAccess.requestContact(widget.worker.id);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (e is AccountApiException &&
          e.error == AccountError.sessionExpired &&
          handleAccountError(context, e) == null) {
        return;
      }
      showSnack(context, context.tr('contact_failed'));
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    switch (result.status) {
      case ContactAccessStatus.granted:
        await showContactSheet(
          context,
          name: widget.worker.name,
          phoneNumber: result.phoneNumber!,
        );
      case ContactAccessStatus.subscriptionRequired:
        if (retry) return;
        await _buyThenRetry();
      case ContactAccessStatus.limitReached:
        if (retry) return;
        showSnack(context, context.tr('contact_limit'));
        await _buyThenRetry();
      case ContactAccessStatus.workerNotSharing:
        showSnack(context, context.tr('contact_not_shared'));
      case ContactAccessStatus.notFound:
        showSnack(context, context.tr('contact_not_found'));
    }
  }

  Future<void> _buyThenRetry() async {
    final bought = await openSubscription(context);
    if (bought && mounted) await _contact(retry: true);
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.worker.name;
    return Semantics(
      button: true,
      enabled: !_busy,
      label: context.tr('contact_name').replaceAll('{name}', name),
      excludeSemantics: true,
      onTap: _busy ? null : _contact,
      child: ActionButton(
        label: context.tr('contact'),
        loading: _busy,
        onPressed: _contact,
      ),
    );
  }
}

/// Shows the number the server released. It is only held by the sheet, never
/// stored, and dialling needs a tap on Call Now.
Future<void> showContactSheet(
  BuildContext context, {
  required String name,
  required String phoneNumber,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(kRadiusL)),
    ),
    builder: (_) => _ContactSheet(name: name, phoneNumber: phoneNumber),
  );
}

class _ContactSheet extends StatelessWidget {
  const _ContactSheet({required this.name, required this.phoneNumber});

  final String name;
  final String phoneNumber;

  Future<void> _call(BuildContext context) async {
    final opened = await phoneDialer.dial(phoneNumber);
    if (!opened && context.mounted) {
      showSnack(context, context.tr('dialer_failed'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(kSpaceL, 0, kSpaceL, kSpaceL),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.tr('worker_contact'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, color: kMuted),
            ),
            const SizedBox(height: kSpaceS),
            Semantics(
              header: true,
              child: Text(
                name,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: kText,
                ),
              ),
            ),
            const SizedBox(height: kSpaceL),
            Container(
              padding: const EdgeInsets.all(kSpaceM),
              decoration: BoxDecoration(
                color: kBg,
                borderRadius: BorderRadius.circular(kRadiusM),
              ),
              child: Column(
                children: [
                  Text(
                    context.tr('mobile_number'),
                    style: const TextStyle(fontSize: 14, color: kMuted),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    formatPhone(phoneNumber),
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                      color: kText,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: kSpaceL),
            ActionButton(
              label: context.tr('call_now'),
              onPressed: () => _call(context),
            ),
            const SizedBox(height: kSpaceS),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                context.tr('close'),
                style: const TextStyle(fontSize: 16),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
