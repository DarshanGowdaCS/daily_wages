import 'dart:convert';
import 'dart:typed_data';

import 'models.dart';

/// Why an account request failed. The UI shows a localized message per kind.
enum AccountError {
  /// No backend is connected for this operation.
  unavailable,
  network,

  /// The login is no longer valid; the user must sign in again.
  sessionExpired,
  invalidNumber,
  invalidOtp,
  otpExpired,
  tooManyAttempts,
  rateLimited,

  /// The number is registered with the other role (worker vs business).
  roleConflict,

  /// The account was blocked or removed and cannot sign in.
  accountUnavailable,

  /// The new number already belongs to another account.
  phoneInUse,

  /// The thing asked about is no longer open, e.g. an expired request.
  gone,
  failed,
}

/// Never put phone numbers, codes or tokens in this exception.
class AccountApiException implements Exception {
  const AccountApiException(this.error, {this.attemptsLeft, this.retryAfter});

  final AccountError error;

  /// For [AccountError.invalidOtp]: tries left before the code is locked.
  final int? attemptsLeft;

  /// For [AccountError.rateLimited] / [AccountError.tooManyAttempts].
  final Duration? retryAfter;

  @override
  String toString() => 'AccountApiException(${error.name})';
}

/// A one-time code the server has sent. The code itself never reaches the app.
class OtpChallenge {
  const OtpChallenge({
    required this.id,
    required this.maskedDestination,
    required this.expiresAt,
    required this.resendAvailableAt,
  });

  final String id;

  /// For display, e.g. `+91 ******3210`.
  final String maskedDestination;
  final DateTime expiresAt;
  final DateTime resendAvailableAt;
}

enum PhoneChangeStage { currentNumber, newNumber }

/// One code the user has to enter during a phone change.
class PhoneChangeStep {
  const PhoneChangeStep({required this.stage, required this.challenge});

  final PhoneChangeStage stage;
  final OtpChallenge challenge;
}

/// Result of verifying one code: either another step, or the finished change.
class PhoneChangeProgress {
  const PhoneChangeProgress.next(PhoneChangeStep this.next)
    : verifiedPhone = null;
  const PhoneChangeProgress.done(String this.verifiedPhone) : next = null;

  final PhoneChangeStep? next;

  /// The new 10-digit number, set once the server has switched it.
  final String? verifiedPhone;
}

enum DeletionStatus {
  /// The server has erased the account.
  completed,

  /// The request is accepted and still being processed.
  received,
}

class DeletionReceipt {
  const DeletionReceipt({required this.status, this.reference});

  final DeletionStatus status;
  final String? reference;
}

/// Saves the name given during registration. Kept apart from [AccountApi] so
/// a backend can offer the rest without it; [AppState] checks for it with `is`.
abstract class ProfileNameApi {
  Future<void> saveName(String name);
}

/// Saves the chosen language. [AppState] checks for it with `is`.
abstract class ProfileLanguageApi {
  Future<void> saveLanguage(String code);
}

/// The code the server stores, or null for languages it does not support yet.
String? serverLanguageCode(AppLanguage language) => switch (language) {
  AppLanguage.english => 'en',
  AppLanguage.hindi => 'hi',
  AppLanguage.kannada => 'kn',
  AppLanguage.tamil => 'ta',
  AppLanguage.telugu => 'te',
  _ => null,
};

enum PrivacyRequestType { access, correction, grievance }

enum ConsentKind { contactSharing }

/// Everything the account screens need from a server. The app ships with
/// [UnavailableAccountApi]; give [AppState] a real implementation once the
/// backend exists. Implementations must:
///  * authenticate every call with the user's session and throw
///    [AccountError.sessionExpired] when it is no longer valid;
///  * check, rate-limit and expire one-time codes on the server;
///  * report [DeletionStatus.completed] only after the data is erased.
abstract class AccountApi {
  /// Invalidates the session on the server.
  Future<void> signOut();

  /// Stores a compressed JPEG/PNG and returns its URL.
  Future<String> uploadProfilePhoto(
    Uint8List bytes, {
    required String mimeType,
  });

  Future<void> removeProfilePhoto();

  /// [newPhone] is a 10-digit number. The first step may ask for a code sent
  /// to the current number, then one sent to [newPhone].
  Future<PhoneChangeStep> beginPhoneChange(String newPhone);

  Future<PhoneChangeProgress> verifyPhoneChange({
    required String challengeId,
    required String otp,
  });

  Future<OtpChallenge> resendOtp(String challengeId);

  /// Sends a code to the registered number to confirm a deletion request.
  Future<OtpChallenge> startDeletionVerification();

  /// Returns a short-lived token that [requestDeletion] needs.
  Future<String> verifyDeletionOtp({
    required String challengeId,
    required String otp,
  });

  Future<DeletionReceipt> requestDeletion({required String reauthToken});

  /// Records the choice on the server; withdrawing is not deletion.
  Future<void> setConsent(ConsentKind kind, {required bool granted});

  /// Returns a reference number when the server gives one.
  Future<String?> submitPrivacyRequest(
    PrivacyRequestType type, {
    String? message,
  });

  Future<String?> submitSupportReport(String message);
}

/// Offline demo: names are accepted and the picture is kept in memory as a
/// data URL instead of being uploaded.
class DemoProfileApi extends UnavailableAccountApi implements ProfileNameApi {
  const DemoProfileApi();

  @override
  Future<void> saveName(String name) async {}

  @override
  Future<String> uploadProfilePhoto(
    Uint8List bytes, {
    required String mimeType,
  }) async => 'data:$mimeType;base64,${base64Encode(bytes)}';

  @override
  Future<void> removeProfilePhoto() async {}
}

class UnavailableAccountApi implements AccountApi {
  const UnavailableAccountApi();

  static Never _no() =>
      throw const AccountApiException(AccountError.unavailable);

  @override
  Future<void> signOut() async => _no();

  @override
  Future<String> uploadProfilePhoto(
    Uint8List bytes, {
    required String mimeType,
  }) async => _no();

  @override
  Future<void> removeProfilePhoto() async => _no();

  @override
  Future<PhoneChangeStep> beginPhoneChange(String newPhone) async => _no();

  @override
  Future<PhoneChangeProgress> verifyPhoneChange({
    required String challengeId,
    required String otp,
  }) async => _no();

  @override
  Future<OtpChallenge> resendOtp(String challengeId) async => _no();

  @override
  Future<OtpChallenge> startDeletionVerification() async => _no();

  @override
  Future<String> verifyDeletionOtp({
    required String challengeId,
    required String otp,
  }) async => _no();

  @override
  Future<DeletionReceipt> requestDeletion({
    required String reauthToken,
  }) async => _no();

  @override
  Future<void> setConsent(ConsentKind kind, {required bool granted}) async =>
      _no();

  @override
  Future<String?> submitPrivacyRequest(
    PrivacyRequestType type, {
    String? message,
  }) async => _no();

  @override
  Future<String?> submitSupportReport(String message) async => _no();
}
