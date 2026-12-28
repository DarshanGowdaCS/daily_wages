import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'account_api.dart';
import 'auth_api.dart';
import 'contact_access.dart';
import 'incoming_requests.dart';
import 'job_request.dart';
import 'models.dart';
import 'request_flow.dart';
import 'session_store.dart';
import 'store_billing.dart';
import 'strings.dart';
import 'subscription_api.dart';
import 'theme.dart';
import 'worker_directory.dart';
import 'worker_api.dart';

/// What a new account must still do after its first verified code. Saved with
/// the session so an interrupted registration resumes where it stopped.
enum OnboardingStep { name, photo }

/// Data lives in memory and is mirrored to [SessionStore] when one is given;
/// there is no backend yet.
class AppState extends ChangeNotifier {
  /// [clock] drives the demo subscription; [contactAccess] and
  /// [subscriptionApi] are replaced by real backend implementations.
  AppState({
    DateTime Function()? clock,
    ContactAccessService? contactAccess,
    WorkerApi? workerApi,
    AccountApi? accountApi,
    WorkerDirectory? workerDirectory,
    RequestApi? requestApi,
    SubscriptionApi? subscriptionApi,
    this.storeBilling,
    this.authApi,
    this.tokens,
    this.store,
  }) : workerApi = workerApi ?? const DemoWorkerApi(),
       accountApi =
           accountApi ??
           (authApi == null
               ? const DemoProfileApi()
               : const UnavailableAccountApi()) {
    final requestApi0 = requestApi ?? const UnavailableRequestApi();
    requests = RequestCenter(requestApi0);
    incoming = IncomingRequests(requestApi0);
    final demo = DemoWorkerDirectory();
    final demoSubscription = DemoSubscriptionApi(clock: clock);
    this.workerDirectory = workerDirectory ?? demo;
    this.subscriptionApi = subscriptionApi ?? demoSubscription;
    this.contactAccess =
        contactAccess ??
        DemoContactAccessService(
          hasActiveSubscription: () => demoSubscription.hasAccess,
          workerAllowsContact: demo.allowsContact,
        );
  }

  final SessionStore? store;
  final WorkerApi workerApi;

  /// Phone-number sign-in through the server. Null keeps the offline demo
  /// login, which accepts any code.
  final AuthApi? authApi;

  /// The session tokens that go with [authApi].
  final SessionTokens? tokens;

  /// Digits in a one-time code: the demo accepts 4, the server sends 6.
  int get otpLength => authApi == null ? 4 : 6;

  /// Worker discovery for businesses. The default is demo data.
  late final WorkerDirectory workerDirectory;

  /// Phone change, photo upload, consent, deletion and logout all go through
  /// this. The default reports every call as unavailable.
  final AccountApi accountApi;
  late final ContactAccessService contactAccess;

  /// Plans, status and purchases; the default is an in-memory demo.
  late final SubscriptionApi subscriptionApi;

  /// The device's store for plans bought there; null when the device has none.
  final StoreBillingGateway? storeBilling;

  /// Requests this business has sent, kept while they are open.
  late final RequestCenter requests;

  /// Requests addressed to this worker; running only while the worker home
  /// is showing and the worker is available.
  late final IncomingRequests incoming;

  @override
  void notifyListeners() {
    super.notifyListeners();
    store?.save(_toJson());
  }

  /// True when a user signed in earlier and has not logged out or deleted.
  bool get isSignedIn => phone.isNotEmpty && role != null;

  Map<String, Object?> _toJson() => {
    'language': language.name,
    'languageSelected': languageSelected,
    'role': role?.name,
    'onboarding': onboarding?.name,
    'phone': phone,
    'workerName': workerName,
    'skills': [for (final s in skills) s.name],
    'primarySkill': primarySkill?.name,
    'available': available,
    'dailyRate': dailyRate,
    'workRadiusKm': workRadiusKm,
    'experienceYears': experienceYears,
    'workerRating': workerRating,
    'workerJobsDone': workerJobsDone,
    'workerArea': workerArea,
    'avatarUrl': avatarUrl?.startsWith('data:') == true ? null : avatarUrl,
    'allowContactSharing': allowContactSharing,
    'businessName': businessName,
    'ownerName': ownerName,
    'businessAddress': businessAddress,
    'businessRating': businessRating,
    'searchAreaName': searchArea?.name,
  };

  /// Loads the saved session. Unreadable data is ignored and the app starts
  /// signed out.
  Future<void> restore() async {
    try {
      final j = await store?.load();
      if (j == null) return;
      Skill? skill(Object? name) =>
          name == null ? null : Skill.values.byName(name as String);
      language = AppLanguage.values.byName(j['language']! as String);
      // Sessions saved before this flag existed already chose a language.
      languageSelected = j['languageSelected'] as bool? ?? true;
      role = j['role'] == null
          ? null
          : UserRole.values.byName(j['role']! as String);
      onboarding = j['onboarding'] == null
          ? null
          : OnboardingStep.values.byName(j['onboarding']! as String);
      phone = j['phone']! as String;
      workerName = j['workerName']! as String;
      skills = {for (final n in j['skills']! as List) skill(n)!};
      primarySkill = skill(j['primarySkill']);
      available = j['available']! as bool;
      dailyRate = j['dailyRate']! as int;
      workRadiusKm = j['workRadiusKm']! as int;
      experienceYears = j['experienceYears']! as int;
      workerRating = (j['workerRating']! as num).toDouble();
      workerJobsDone = j['workerJobsDone']! as int;
      workerArea = j['workerArea']! as String;
      avatarUrl = j['avatarUrl'] as String?;
      allowContactSharing = j['allowContactSharing']! as bool;
      businessName = j['businessName']! as String;
      ownerName = j['ownerName']! as String;
      businessAddress = j['businessAddress']! as String;
      businessRating = (j['businessRating']! as num).toDouble();
      final areaName = j['searchAreaName'] as String?;
      searchArea = areaName == null ? null : SearchArea.named(areaName);
    } on Object {
      phone = '';
      role = null;
      onboarding = null;
    }
    // With server sign-in, a saved profile without tokens is not a session.
    final session = tokens;
    if (session != null && isSignedIn && !await session.hasSession) {
      phone = '';
      role = null;
      onboarding = null;
    }
    if (session != null && isSignedIn && role == UserRole.worker) {
      unawaited(loadWorkerProfile().catchError((Object _) {}));
    }
  }

  // ---- Session ----
  AppLanguage language = AppLanguage.english;

  /// False until the user picks a language, so the picker shows once.
  bool languageSelected = false;
  UserRole? role;

  /// Set while a new account is being registered; null once it is complete.
  OnboardingStep? onboarding;
  String phone = '';

  String tr(String key) => translate(language, key);

  Color get accent => kBlue;

  void setLanguage(AppLanguage value) {
    language = value;
    languageSelected = true;
    notifyListeners();
    _syncLanguage();
  }

  void setRole(UserRole value) {
    role = value;
    notifyListeners();
  }

  void signIn(String phoneNumber) {
    phone = phoneNumber;
    notifyListeners();
  }

  /// Completes a sign-in the server has verified. The server decides the role.
  Future<void> signInWithSession(AuthSession session) async {
    await tokens?.set(session.tokens);
    role = session.role;
    phone = '+91 ${session.nationalNumber}';
    // A new device has no picture until the server tells it.
    avatarUrl = session.photoUrl;
    // The server has no name for an account that never finished registering.
    onboarding = session.name.isEmpty ? OnboardingStep.name : null;
    if (session.role == UserRole.worker) {
      // Replace the demo profile with what the server holds for this worker.
      workerName = session.name.isEmpty ? 'New worker' : session.name;
      skills = {};
      primarySkill = null;
      available = false;
      allowContactSharing = false;
    } else {
      businessName = session.name.isEmpty ? 'My Business' : session.name;
    }
    notifyListeners();
    _syncLanguage();
  }

  /// Saves the name asked for during registration, then moves on to the
  /// photo. Throws when the server cannot be reached, so the screen can retry.
  Future<void> saveRegistrationName(String name) async {
    final clean = name.trim();
    final api = accountApi;
    if (api is ProfileNameApi) await (api as ProfileNameApi).saveName(clean);
    if (role == UserRole.business) {
      businessName = clean;
    } else {
      workerName = clean;
    }
    onboarding = OnboardingStep.photo;
    notifyListeners();
  }

  /// Starts registration for an account the offline demo just created.
  void beginRegistration() {
    onboarding = OnboardingStep.name;
    notifyListeners();
  }

  void finishOnboarding() {
    onboarding = null;
    notifyListeners();
  }

  /// Loads the worker's skills, availability and contact choice from the
  /// server. Throws when the server cannot be reached.
  Future<void> loadWorkerProfile() async {
    final api = workerApi;
    if (api is! WorkerProfileApi) return;
    final profile = await (api as WorkerProfileApi).fetchProfile();
    if (profile.name.isNotEmpty) workerName = profile.name;
    skills = profile.skills;
    if (primarySkill != null && !skills.contains(primarySkill)) {
      primarySkill = null;
    }
    available = profile.available;
    allowContactSharing = profile.allowContact;
    notifyListeners();
  }

  /// Sends the worker's position so businesses nearby can find them. The
  /// server stores it; searches only ever show a rounded position.
  Future<void> publishWorkerLocation(double latitude, double longitude) async {
    final api = workerApi;
    if (api is! WorkerProfileApi) return;
    await (api as WorkerProfileApi).updateProfile(
      latitude: latitude,
      longitude: longitude,
    );
  }

  // Best effort: a failed sync is retried on the next change or sign-in.
  void _syncLanguage() {
    final api = accountApi;
    final code = serverLanguageCode(language);
    if (api is! ProfileLanguageApi || code == null) return;
    if (tokens == null || !isSignedIn) return;
    unawaited(
      (api as ProfileLanguageApi).saveLanguage(code).catchError((Object _) {}),
    );
  }

  void _syncBusinessName(String name) {
    final api = accountApi;
    if (api is! ProfileNameApi || tokens == null || !isSignedIn) return;
    unawaited((api as ProfileNameApi).saveName(name).catchError((Object _) {}));
  }

  // Best effort: a failed sync is retried on the next change or sign-in.
  void _pushProfile({String? name, bool? allowContact}) {
    final api = workerApi;
    if (api is! WorkerProfileApi || tokens == null || !isSignedIn) return;
    unawaited(
      (api as WorkerProfileApi)
          .updateProfile(name: name, allowContact: allowContact)
          .catchError((Object _) {}),
    );
  }

  /// Stores a number the backend has verified, e.g. `9876543210`.
  void setVerifiedPhone(String nationalNumber) {
    phone = '+91 $nationalNumber';
    notifyListeners();
  }

  /// Ends the session and removes the profile and identifiers kept on this
  /// device so the next person using it cannot see them. The language
  /// choice stays.
  void signOut() {
    unawaited(tokens?.clear());
    phone = '';
    role = null;
    onboarding = null;
    workerName = 'New worker';
    skills = {};
    primarySkill = null;
    available = true;
    dailyRate = 800;
    workRadiusKm = 10;
    workerRating = 0;
    workerJobsDone = 0;
    experienceYears = 0;
    workerArea = '';
    avatarUrl = null;
    allowContactSharing = false;
    businessName = 'My Business';
    ownerName = '';
    businessAddress = '';
    businessRating = 0;
    subscription = SubscriptionInfo.none;
    resetSearch();
    requests.clear();
    incoming.stop();
    notifyListeners();
  }

  // ---- Worker profile ----
  String workerName = 'Ramesh Kumar';
  Set<Skill> skills = {Skill.mason, Skill.helper};
  Skill? primarySkill = Skill.mason;
  bool available = true;
  int dailyRate = 800;
  int workRadiusKm = 10;
  int experienceYears = 5;
  double workerRating = 4.5;
  int workerJobsDone = 32;

  /// Approximate locality shown to businesses; never a full address.
  String workerArea = 'Sector 12';

  /// Uploaded profile picture; null shows the default avatar.
  String? avatarUrl;

  /// Explicit consent to share the phone number with subscribed businesses.
  bool allowContactSharing = false;

  /// The chosen main skill, or the first selected skill if none is valid.
  Skill? get mainSkill {
    if (primarySkill != null && skills.contains(primarySkill)) {
      return primarySkill;
    }
    for (final s in Skill.workerOptions) {
      if (skills.contains(s)) return s;
    }
    return null;
  }

  void setWorkerName(String value) {
    if (value.trim().isEmpty) return;
    workerName = value.trim();
    notifyListeners();
    _pushProfile(name: workerName);
  }

  void setSkills(Set<Skill> value) {
    skills = value;
    if (primarySkill != null && !value.contains(primarySkill)) {
      primarySkill = null;
    }
    notifyListeners();
  }

  void setPrimarySkill(Skill value) {
    if (!skills.contains(value)) return;
    primarySkill = value;
    notifyListeners();
  }

  /// True while an availability change is waiting for the backend.
  bool availabilityBusy = false;

  /// Shows [value] immediately and rolls back if the backend rejects it.
  /// Returns false when the change failed or another one is in progress.
  /// A worker with no skills cannot go available: nobody could find them.
  Future<bool> setAvailable(bool value) async {
    if (availabilityBusy || (value && skills.isEmpty)) return false;
    final previous = available;
    available = value;
    availabilityBusy = true;
    notifyListeners();
    var ok = true;
    try {
      await workerApi.updateAvailability(available: value);
    } on Object {
      available = previous;
      ok = false;
    }
    if (ok) {
      // The hint under the switch tells the worker that Available means
      // subscribed businesses may see the number.
      allowContactSharing = value;
      _pushProfile(allowContact: value);
    }
    availabilityBusy = false;
    notifyListeners();
    return ok;
  }

  /// Saves [value] to the backend, then updates the local profile.
  /// Returns false when empty or when the backend call fails.
  Future<bool> saveSkills(Set<Skill> value) async {
    if (value.isEmpty) return false;
    try {
      await workerApi.updateSkills(value);
    } on Object {
      return false;
    }
    setSkills(value);
    return true;
  }

  void setDailyRate(int value) {
    dailyRate = value;
    notifyListeners();
  }

  void setWorkRadius(int value) {
    workRadiusKm = value;
    notifyListeners();
  }

  void setExperience(int years) {
    experienceYears = years.clamp(0, 60);
    notifyListeners();
  }

  void setWorkerArea(String value) {
    workerArea = value.trim();
    notifyListeners();
  }

  void setAvatarUrl(String? value) {
    avatarUrl = value;
    notifyListeners();
  }

  void setAllowContactSharing(bool value) {
    allowContactSharing = value;
    notifyListeners();
    _pushProfile(allowContact: value);
  }

  // ---- Business ----
  String businessName = 'Sharma Builders';
  String ownerName = 'Mr. Sharma';
  String businessAddress = 'Sector 12, Near Bus Stand';
  double businessRating = 4.6;

  void setBusinessName(String value) {
    if (value.trim().isEmpty) return;
    businessName = value.trim();
    notifyListeners();
    if (role == UserRole.business) _syncBusinessName(businessName);
  }

  // ---- Business subscription ----

  /// The server's last answer, kept in memory only. It is for display; the
  /// server re-checks access whenever a number is requested.
  SubscriptionInfo subscription = SubscriptionInfo.none;

  /// Throws when the server cannot be asked; the last answer stays.
  Future<void> refreshSubscription() async {
    subscription = await subscriptionApi.status();
    notifyListeners();
  }

  /// Applies purchases the store still holds (for example after a reinstall or
  /// a crash before the server answered), then asks the server for the plan.
  /// Returns how many of them switched a plan on. Throws when the server
  /// cannot be asked.
  Future<int> restorePurchases() async {
    var restored = 0;
    final gateway = storeBilling;
    if (gateway != null) {
      List<StoreReceipt> held;
      try {
        held = await gateway.unfinished();
      } on Object {
        held = const [];
      }
      for (final receipt in held) {
        final result = await subscriptionApi.restoreStorePurchase(receipt);
        if (result == RestoreResult.none) continue;
        if (result == RestoreResult.restored) restored++;
        try {
          await gateway.finish(receipt);
        } on Object {
          // Still held by the store; the next restore finishes it.
        }
      }
    }
    await refreshSubscription();
    return restored;
  }

  /// The in-app inbox as the server last reported it.
  Inbox inbox = Inbox.empty;

  /// Throws when the server cannot be asked; the last inbox stays.
  Future<void> refreshInbox() async {
    inbox = await subscriptionApi.notifications();
    notifyListeners();
  }

  Future<void> markInboxRead() async {
    await subscriptionApi.markNotificationsRead();
    await refreshInbox();
  }

  // ---- Find workers (business) ----

  /// Skill categories shown on the business home. Starts with the built-in
  /// list; [loadCategories] swaps in the server's list when it answers.
  List<Skill> categories = Skill.workerOptions;

  /// Where the business is looking for workers. A chosen place name is saved;
  /// device coordinates are kept in memory only.
  SearchArea? searchArea;

  /// True once location was offered since sign-in, so it is not offered again
  /// each time the home screen is rebuilt.
  bool locationOffered = false;

  Future<void> loadCategories() async {
    try {
      final list = await workerDirectory.fetchSkills();
      if (list.isEmpty) return;
      categories = list;
      notifyListeners();
    } on Object {
      // Keep the built-in categories.
    }
  }

  void setSearchArea(SearchArea? value) {
    if (value == searchArea) return;
    searchArea = value;
    notifyListeners();
  }

  void resetSearch() {
    searchArea = null;
    locationOffered = false;
    categories = Skill.workerOptions;
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({
    super.key,
    required AppState super.notifier,
    required super.child,
  });

  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope missing above this context');
    return scope!.notifier!;
  }

  /// Reads the state without subscribing; safe to call from initState.
  static AppState read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope missing above this context');
    return scope!.notifier!;
  }
}

extension AppContext on BuildContext {
  AppState get app => AppScope.of(this);
  Color get accent => app.accent;
  String tr(String key) => app.tr(key);
}
