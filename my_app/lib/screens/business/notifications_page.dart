import 'package:material_ui/material_ui.dart';

import '../../account_api.dart';
import '../../account_ui.dart';
import '../../app_state.dart';
import '../../models.dart';
import '../../subscription_api.dart';
import '../../theme.dart';
import '../../widgets.dart';

/// The in-app inbox: payment results, refunds and plan reminders. The server
/// sends what happened; the words are written here so they follow the chosen
/// language. Nothing is pushed to the device; this list is read when opened.
class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  List<AppNotification>? _items;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final app = AppScope.read(context);
    setState(() => _error = null);
    try {
      await app.refreshInbox();
      if (!mounted) return;
      // Keep what was unread highlighted while this page is open.
      setState(() => _items = app.inbox.items);
      if (app.inbox.unread > 0) app.markInboxRead().ignore();
    } on Object catch (e) {
      if (!mounted) return;
      if (e is AccountApiException &&
          e.error == AccountError.sessionExpired &&
          handleAccountError(context, e) == null) {
        return;
      }
      setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final shown = items == null
        ? null
        : [
            for (final n in items)
              if (notificationText(context, n) != null) n,
          ];
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: topBar(context, context.tr('notifications')),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.all(kSpaceM),
            children: [
              if (_error != null && shown == null)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: kSpaceM,
                  children: [
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        accountErrorText(context, _error!),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 16, color: kRed),
                      ),
                    ),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                      ),
                      onPressed: _load,
                      child: Text(
                        context.tr('retry'),
                        style: const TextStyle(fontSize: 16),
                      ),
                    ),
                  ],
                )
              else if (shown == null)
                const Padding(
                  padding: EdgeInsets.all(kSpaceXL),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: kSpaceXL),
                  child: Text(
                    context.tr('notif_empty'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 16, color: kMuted),
                  ),
                )
              else
                for (final n in shown) _NotificationTile(item: n),
            ],
          ),
        ),
      ),
    );
  }
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({required this.item});

  final AppNotification item;

  @override
  Widget build(BuildContext context) {
    final text = notificationText(context, item) ?? '';
    final date = item.createdAt;
    return Semantics(
      container: true,
      label: [if (!item.read) context.tr('notif_new'), text].join(', '),
      child: ExcludeSemantics(
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            _icon(item.kind),
            color: item.read ? kMuted : kBlue,
          ),
          title: Text(
            text,
            style: TextStyle(
              fontSize: 16,
              fontWeight: item.read ? FontWeight.w500 : FontWeight.w800,
              color: kText,
            ),
          ),
          subtitle: date == null
              ? null
              : Text(
                  formatDate(date.toLocal()),
                  style: const TextStyle(fontSize: 14, color: kMuted),
                ),
        ),
      ),
    );
  }

  static IconData _icon(String kind) => switch (kind) {
    'payment_succeeded' => Icons.check_circle_outline,
    'payment_failed' => Icons.error_outline,
    'payment_refunded' => Icons.undo,
    _ => Icons.schedule,
  };
}

/// The message for a notification, or null for a kind this version of the
/// app does not know (it is then left out rather than shown as raw text).
String? notificationText(BuildContext context, AppNotification n) {
  final d = n.data;
  String plan() => d['planName'] is String ? d['planName']! as String : '';
  String amount() =>
      d['amountInr'] is int ? formatRupees(d['amountInr']! as int) : '';
  String date() {
    final at = d['expiresAt'];
    final parsed = at is String ? DateTime.tryParse(at) : null;
    return parsed == null ? '' : formatDate(parsed.toLocal());
  }

  final key = switch (n.kind) {
    'payment_succeeded' => 'notif_payment_succeeded',
    'payment_failed' =>
      d['retry'] == true ? 'notif_payment_failed_retry' : 'notif_payment_failed',
    'payment_refunded' =>
      d['ended'] == true
          ? 'notif_payment_refunded_ended'
          : 'notif_payment_refunded',
    'subscription_expiring' => 'notif_subscription_expiring',
    'subscription_expired' => 'notif_subscription_expired',
    'subscription_revoked' => 'notif_subscription_revoked',
    _ => null,
  };
  if (key == null) return null;
  return context
      .tr(key)
      .replaceAll('{plan}', plan())
      .replaceAll('{amount}', amount())
      .replaceAll('{date}', date());
}
