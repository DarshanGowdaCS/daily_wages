import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../account_api.dart';
import '../../account_ui.dart';
import '../../app_state.dart';
import '../../incoming_requests.dart';
import '../../job_request.dart';
import '../../theme.dart';
import '../../widgets.dart';

/// Requests from businesses, shown only while the worker is available and the
/// app is in front. Nothing is answered for the worker; each card needs an
/// explicit Accept or Decline.
class JobRequestsSection extends StatefulWidget {
  const JobRequestsSection({super.key});

  @override
  State<JobRequestsSection> createState() => _JobRequestsSectionState();
}

class _JobRequestsSectionState extends State<JobRequestsSection>
    with WidgetsBindingObserver {
  late final IncomingRequests _incoming;
  bool _foreground = true;
  bool _sessionHandled = false;

  @override
  void initState() {
    super.initState();
    _incoming = AppScope.read(context).incoming..addListener(_onChanged);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reading it here subscribes us, so a change of availability comes back.
    context.app.available;
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final incoming = _incoming..removeListener(_onChanged);
    scheduleMicrotask(incoming.stop);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _sync();
  }

  void _sync() {
    if (!mounted) return;
    final want = AppScope.read(context).available && _foreground;
    if (want) {
      _incoming.start();
    } else {
      _incoming.stop();
    }
  }

  void _onChanged() {
    if (_incoming.error == AccountError.sessionExpired && !_sessionHandled) {
      _sessionHandled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          handleAccountError(
            context,
            const AccountApiException(AccountError.sessionExpired),
          );
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _incoming,
      builder: (context, _) {
        final error = _incoming.error;
        final showError =
            error != null &&
            error != AccountError.unavailable &&
            error != AccountError.sessionExpired;
        if (_incoming.items.isEmpty && !showError) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: kSpaceXL),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  context.tr('job_requests'),
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: kText,
                  ),
                ),
              ),
              const SizedBox(height: kSpaceM),
              if (showError)
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        context.tr('job_requests_failed'),
                        style: const TextStyle(fontSize: 16, color: kMuted),
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(64, 48),
                      ),
                      onPressed: _incoming.reload,
                      child: Text(
                        context.tr('retry'),
                        style: const TextStyle(fontSize: 16),
                      ),
                    ),
                  ],
                ),
              for (final r in _incoming.items)
                Padding(
                  padding: const EdgeInsets.only(bottom: kSpaceM),
                  child: JobRequestCard(
                    key: ValueKey(r.id),
                    request: r,
                    busy: _incoming.isBusy(r.id),
                    onRespond: (accept) => _respond(r, accept),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _respond(JobRequest r, bool accept) async {
    final name = r.businessName ?? context.tr('req_business_fallback');
    final outcome = await _incoming.respond(r.id, accept: accept);
    if (!mounted) return;
    switch (outcome) {
      case RespondOutcome.accepted:
        showSnack(
          context,
          context.tr('job_accepted').replaceAll('{name}', name),
        );
      case RespondOutcome.declined:
        showSnack(
          context,
          context.tr('job_declined').replaceAll('{name}', name),
        );
      case RespondOutcome.gone:
        showSnack(context, context.tr('req_gone'));
      case RespondOutcome.failed:
        showSnack(context, context.tr('req_respond_failed'));
      case RespondOutcome.sessionExpired:
        handleAccountError(
          context,
          const AccountApiException(AccountError.sessionExpired),
        );
    }
  }
}

class JobRequestCard extends StatelessWidget {
  const JobRequestCard({
    super.key,
    required this.request,
    required this.busy,
    required this.onRespond,
  });

  final JobRequest request;
  final bool busy;
  final ValueChanged<bool> onRespond;

  @override
  Widget build(BuildContext context) {
    final name = request.businessName ?? context.tr('req_business_fallback');
    final skill = request.skill.label(context.app.language);
    final wants = context.tr('req_wants').replaceAll('{skill}', skill);
    final area = request.areaName;
    final near = area == null
        ? null
        : context.tr('req_near').replaceAll('{area}', area);
    final details = request.details;
    return Container(
      padding: const EdgeInsets.all(kSpaceM),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(kRadiusM),
        border: Border.all(color: kBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F000000),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            label: [name, wants, ?near, ?details].join(', '),
            child: ExcludeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: kText,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    wants,
                    style: const TextStyle(fontSize: 16, color: kText),
                  ),
                  if (near != null)
                    Text(
                      near,
                      style: const TextStyle(fontSize: 15, color: kMuted),
                    ),
                  if (details != null && details.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      details,
                      style: const TextStyle(fontSize: 15, color: kMuted),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: kSpaceM),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                  ),
                  onPressed: busy ? null : () => onRespond(false),
                  child: Text(
                    context.tr('decline'),
                    style: const TextStyle(fontSize: 16),
                  ),
                ),
              ),
              const SizedBox(width: kSpaceM),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: kGreenDark,
                    minimumSize: const Size.fromHeight(56),
                  ),
                  onPressed: busy ? null : () => onRespond(true),
                  child: busy
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        )
                      : Text(
                          context.tr('accept'),
                          style: const TextStyle(fontSize: 16),
                        ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
