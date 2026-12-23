import 'package:url_launcher/url_launcher.dart';

enum ContactAccessStatus {
  granted,
  subscriptionRequired,

  /// The plan is active but its contact allowance is used up.
  limitReached,
  workerNotSharing,
  notFound,
}

class ContactAccessResult {
  const ContactAccessResult(this.status, [this.phoneNumber]);

  final ContactAccessStatus status;

  /// Worker number in +91XXXXXXXXXX form; only set when [status] is granted.
  final String? phoneNumber;

  bool get granted => status == ContactAccessStatus.granted;
}

/// The only way the app obtains a worker's phone number.
///
/// Production implementation must call the backend, which has to verify:
///  1. the business is authenticated,
///  2. the business has an active subscription (checked server-side),
///  3. the worker has consented to share their number.
/// Only then may it return the number. Client-side checks are not security.
abstract class ContactAccessService {
  Future<ContactAccessResult> requestContact(int workerId);
}

/// In-memory stand-in for the backend. Demo numbers only.
class DemoContactAccessService implements ContactAccessService {
  DemoContactAccessService({
    required this.hasActiveSubscription,
    required this.workerAllowsContact,
  });

  final bool Function() hasActiveSubscription;

  /// Returns null when the worker does not exist.
  final bool? Function(int workerId) workerAllowsContact;

  @override
  Future<ContactAccessResult> requestContact(int workerId) async {
    if (!hasActiveSubscription()) {
      return const ContactAccessResult(
        ContactAccessStatus.subscriptionRequired,
      );
    }
    final allows = workerAllowsContact(workerId);
    if (allows == null) {
      return const ContactAccessResult(ContactAccessStatus.notFound);
    }
    if (!allows) {
      return const ContactAccessResult(ContactAccessStatus.workerNotSharing);
    }
    return ContactAccessResult(
      ContactAccessStatus.granted,
      '+91900000${workerId.toString().padLeft(4, '0')}',
    );
  }
}

/// "+919000000001" -> "+91 90000 00001".
String formatPhone(String e164) {
  if (!e164.startsWith('+91') || e164.length != 13) return e164;
  final n = e164.substring(3);
  return '+91 ${n.substring(0, 5)} ${n.substring(5)}';
}

/// Thin wrapper over the platform dialer so tests can replace it.
class PhoneDialer {
  Future<bool> dial(String number) =>
      launchUrl(Uri(scheme: 'tel', path: number));
}

PhoneDialer phoneDialer = PhoneDialer();
