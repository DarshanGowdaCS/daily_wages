import 'package:material_ui/material_ui.dart';

import 'models.dart';
import 'strings.dart';
import 'theme.dart';

/// All app data lives in memory; there is no backend yet.
class AppState extends ChangeNotifier {
  AppState() {
    _seed();
  }

  int _nextId = 100;
  int _id() => _nextId++;

  // ---- Session ----
  AppLanguage language = AppLanguage.english;
  UserRole? role;
  String phone = '';

  String tr(String key) => translate(language, key);

  Color get accent => kBlue;

  void setLanguage(AppLanguage value) {
    language = value;
    notifyListeners();
  }

  void setRole(UserRole value) {
    role = value;
    notifyListeners();
  }

  void signIn(String phoneNumber) {
    phone = phoneNumber;
    if (deletionPhone == phoneNumber && deletionDue) _purgeAccount();
    notifyListeners();
  }

  // ---- Account deletion ----
  /// Grace period during which a deletion request can still be cancelled.
  static const deletionGrace = Duration(hours: 48);

  DateTime? deletionScheduledAt;
  String? deletionPhone;

  bool get deletionPending => deletionScheduledAt != null;
  bool get deletionDue =>
      deletionScheduledAt != null &&
      !DateTime.now().isBefore(deletionScheduledAt!);

  void requestDeletion() {
    deletionScheduledAt = DateTime.now().add(deletionGrace);
    deletionPhone = phone;
    notifyListeners();
  }

  void cancelDeletion() {
    deletionScheduledAt = null;
    deletionPhone = null;
    notifyListeners();
  }

  /// Demo stand-in for the server-side erasure job.
  void _purgeAccount() {
    deletionScheduledAt = null;
    deletionPhone = null;
    workerName = 'New worker';
    skills = {};
    available = true;
    alertsOn = true;
    dailyRate = 800;
    workRadiusKm = 10;
    workerRating = 0;
    workerJobsDone = 0;
    businessName = 'My Business';
    ownerName = '';
    businessAddress = '';
    businessRating = 0;
    hiredBefore = 0;
    _seed();
    applications.clear();
    records.clear();
    postedJobs.clear();
  }

  void signOut() {
    phone = '';
    role = null;
    notifyListeners();
  }

  // ---- Worker profile ----
  String workerName = 'Ramesh Kumar';
  Set<Skill> skills = {Skill.mason, Skill.helper};
  bool available = true;
  bool alertsOn = true;
  int dailyRate = 800;
  int workRadiusKm = 10;
  double workerRating = 4.5;
  int workerJobsDone = 32;

  String get workerFirstName => workerName.split(' ').first;

  void setWorkerName(String value) {
    if (value.trim().isEmpty) return;
    workerName = value.trim();
    notifyListeners();
  }

  void setSkills(Set<Skill> value) {
    skills = value;
    notifyListeners();
  }

  void setAvailable(bool value) {
    available = value;
    notifyListeners();
  }

  void setAlerts(bool value) {
    alertsOn = value;
    notifyListeners();
  }

  void setDailyRate(int value) {
    dailyRate = value;
    notifyListeners();
  }

  void setWorkRadius(int value) {
    workRadiusKm = value;
    notifyListeners();
  }

  // ---- Worker jobs ----
  late List<Job> openJobs;
  late List<JobApplication> applications;
  late List<WorkRecord> records;

  JobApplication? applicationFor(Job job) {
    for (final a in applications) {
      if (a.job.id == job.id) return a;
    }
    return null;
  }

  List<Job> get jobsNearby =>
      openJobs.where((j) => j.distanceKm <= workRadiusKm).toList()
        ..sort((a, b) => a.distanceKm.compareTo(b.distanceKm));

  int get newJobsCount =>
      jobsNearby.where((j) => applicationFor(j) == null).length;

  /// Returns false if the worker had already applied.
  bool applyTo(Job job) {
    if (applicationFor(job) != null) return false;
    applications.insert(0, JobApplication(job, ApplicationStatus.waiting));
    notifyListeners();
    return true;
  }

  void checkIn(JobApplication application) {
    application.checkedInAt = formatTime(TimeOfDay.now());
    notifyListeners();
  }

  int get monthTotal => records.fold(0, (sum, r) => sum + r.amount);
  int get monthReceived =>
      records.where((r) => r.paid).fold(0, (sum, r) => sum + r.amount);
  int get monthPending => monthTotal - monthReceived;
  int get daysWorked => records.fold(0, (sum, r) => sum + r.days);

  /// Reports every unpaid record; returns how many were newly reported.
  int reportPendingPayments() {
    var count = 0;
    for (final r in records) {
      if (!r.paid && !r.reported) {
        r.reported = true;
        count++;
      }
    }
    if (count > 0) notifyListeners();
    return count;
  }

  // ---- Business ----
  String businessName = 'Sharma Builders';
  String ownerName = 'Mr. Sharma';
  String businessAddress = 'Sector 12, Near Bus Stand';
  double businessRating = 4.6;
  final int _baseJobsPosted = 46;
  int hiredBefore = 206;
  late List<PostedJob> postedJobs;
  late List<AvailableWorker> availableWorkers;

  int get jobsPostedTotal => _baseJobsPosted + postedJobs.length;
  int get workersHiredTotal => hiredBefore + totalHired;
  int get activeJobs => postedJobs.length;
  int get totalApplied => postedJobs.fold(0, (sum, j) => sum + j.appliedCount);
  int get totalHired => postedJobs.fold(0, (sum, j) => sum + j.hiredCount);

  void setBusinessName(String value) {
    if (value.trim().isEmpty) return;
    businessName = value.trim();
    notifyListeners();
  }

  PostedJob? postedJobById(int id) {
    for (final j in postedJobs) {
      if (j.id == id) return j;
    }
    return null;
  }

  PostedJob postJob({
    required Skill skill,
    required int count,
    required int pay,
    required DateTime date,
    required TimeOfDay start,
    required String address,
    required Set<Facility> facilities,
    required String notes,
  }) {
    final job = PostedJob(
      id: _id(),
      skill: skill,
      count: count,
      pay: pay,
      date: date,
      start: start,
      address: address,
      facilities: facilities,
      notes: notes,
    );
    postedJobs.insert(0, job);
    notifyListeners();
    return job;
  }

  /// Returns false when every position is already filled.
  bool hire(PostedJob job, Applicant applicant) {
    if (job.hiredCount >= job.count) return false;
    applicant.status = ApplicantStatus.hired;
    notifyListeners();
    return true;
  }

  void reject(Applicant applicant) {
    applicant.status = ApplicantStatus.rejected;
    notifyListeners();
  }

  /// Hired workers of today's jobs, paired with their job.
  List<(PostedJob, Applicant)> get todaysWork => [
    for (final job in postedJobs.where((j) => j.isToday))
      for (final a in job.applicants.where(
        (a) => a.status == ApplicantStatus.hired,
      ))
        (job, a),
  ];

  void markAbsent(Applicant a) {
    a.attendance = Attendance.absent;
    notifyListeners();
  }

  void reportAbsent(Applicant a) {
    a.reported = true;
    notifyListeners();
  }

  void pay(Applicant a) {
    a.paid = true;
    notifyListeners();
  }

  /// Pays every worker who reached and is still unpaid; returns the total.
  int payAllReached() {
    var total = 0;
    for (final (job, a) in todaysWork) {
      if (a.attendance == Attendance.reached && !a.paid) {
        a.paid = true;
        total += job.pay;
      }
    }
    notifyListeners();
    return total;
  }

  int get unpaidReachedTotal => todaysWork
      .where((e) => e.$2.attendance == Attendance.reached && !e.$2.paid)
      .fold(0, (sum, e) => sum + e.$1.pay);

  void rate(Applicant a, int stars) {
    a.givenRating = stars;
    notifyListeners();
  }

  void toggleInvite(AvailableWorker w) {
    w.invited = !w.invited;
    notifyListeners();
  }

  // ---- Seed data ----
  void _seed() {
    final t = today();
    final tm = tomorrow();
    const t7 = TimeOfDay(hour: 7, minute: 0);

    final mason = Job(
      id: 1,
      skill: Skill.mason,
      business: 'Sharma Builders',
      distanceKm: 1.2,
      rating: 4.6,
      wage: 800,
      needed: 3,
      date: t,
      start: t7,
      end: const TimeOfDay(hour: 17, minute: 0),
      address: 'Sector 12, Near Bus Stand',
      lunch: true,
    );
    final helper = Job(
      id: 2,
      skill: Skill.helper,
      business: 'Raj Constructions',
      distanceKm: 2.5,
      rating: 4.1,
      wage: 550,
      needed: 5,
      date: t,
      start: const TimeOfDay(hour: 8, minute: 0),
      end: const TimeOfDay(hour: 17, minute: 0),
      address: 'Phase 2, Main Road',
    );
    final painter = Job(
      id: 3,
      skill: Skill.painter,
      business: 'Home work',
      distanceKm: 4,
      wage: 700,
      needed: 2,
      date: tm,
      start: const TimeOfDay(hour: 9, minute: 0),
      end: const TimeOfDay(hour: 18, minute: 0),
      address: 'Green Park Lane',
      verified: false,
    );
    final loading = Job(
      id: 4,
      skill: Skill.loading,
      business: 'Gupta Traders',
      distanceKm: 1.8,
      rating: 4.3,
      wage: 650,
      needed: 4,
      date: t,
      start: const TimeOfDay(hour: 6, minute: 0),
      end: const TimeOfDay(hour: 12, minute: 0),
      address: 'Grain Market, Gate 2',
    );
    final carpenter = Job(
      id: 5,
      skill: Skill.carpenter,
      business: 'Verma Interiors',
      distanceKm: 3.2,
      rating: 4.5,
      wage: 900,
      needed: 2,
      date: tm,
      start: const TimeOfDay(hour: 9, minute: 0),
      end: const TimeOfDay(hour: 18, minute: 0),
      address: 'Sector 9, Market Road',
      lunch: true,
    );
    final cleaning = Job(
      id: 6,
      skill: Skill.cleaning,
      business: 'City Mall',
      distanceKm: 5.5,
      rating: 4,
      wage: 500,
      needed: 6,
      date: t,
      start: const TimeOfDay(hour: 6, minute: 0),
      end: const TimeOfDay(hour: 14, minute: 0),
      address: 'MG Road',
    );
    openJobs = [mason, helper, painter, loading, carpenter, cleaning];

    applications = [
      JobApplication(mason, ApplicationStatus.accepted),
      JobApplication(helper, ApplicationStatus.waiting),
      JobApplication(painter, ApplicationStatus.full),
    ];

    records = [
      WorkRecord(
        skill: Skill.mason,
        title: 'Mason – Sharma Builders',
        when: 'Today',
        amount: 800,
        paid: false,
      ),
      WorkRecord(
        skill: Skill.loading,
        title: 'Loading',
        when: 'Yesterday',
        amount: 600,
      ),
      WorkRecord(
        skill: Skill.helper,
        title: 'Helper',
        when: '10 Dec',
        amount: 550,
      ),
      WorkRecord(
        skill: null,
        title: 'Earlier this month',
        when: '15 days',
        amount: 10450,
        days: 15,
      ),
    ];

    final masonPost = PostedJob(
      id: 1,
      skill: Skill.mason,
      count: 3,
      pay: 800,
      date: t,
      start: t7,
      address: businessAddress,
      facilities: {Facility.lunch},
      applicants: [
        Applicant(
          id: 1,
          name: 'Ramesh Kumar',
          rating: 4.5,
          jobs: 32,
          distanceKm: 1.2,
          status: ApplicantStatus.hired,
          attendance: Attendance.reached,
          reachedAt: '7:05 AM',
        ),
        Applicant(
          id: 2,
          name: 'Suresh Patil',
          rating: 4.8,
          jobs: 51,
          distanceKm: 3,
          status: ApplicantStatus.hired,
          attendance: Attendance.reached,
          reachedAt: '6:55 AM',
        ),
        Applicant(
          id: 3,
          name: 'Anil Yadav',
          rating: 3.9,
          jobs: 8,
          distanceKm: 5,
          verified: false,
        ),
        Applicant(
          id: 4,
          name: 'Dinesh Bhoir',
          rating: 4.0,
          jobs: 12,
          distanceKm: 4,
        ),
        Applicant(
          id: 5,
          name: 'Prakash Rane',
          rating: 4.3,
          jobs: 20,
          distanceKm: 6,
        ),
      ],
    );
    final helperPost = PostedJob(
      id: 2,
      skill: Skill.helper,
      count: 5,
      pay: 550,
      date: tm,
      start: const TimeOfDay(hour: 8, minute: 0),
      address: businessAddress,
      applicants: [
        Applicant(
          id: 6,
          name: 'Kamal Jadhav',
          rating: 4.2,
          jobs: 18,
          distanceKm: 2,
          status: ApplicantStatus.hired,
        ),
        Applicant(
          id: 7,
          name: 'Arjun Thakur',
          rating: 4.4,
          jobs: 25,
          distanceKm: 3.5,
          status: ApplicantStatus.hired,
        ),
      ],
    );
    postedJobs = [masonPost, helperPost];

    availableWorkers = [
      AvailableWorker(
        id: 1,
        name: 'Mohan Lal',
        skill: Skill.mason,
        rating: 4.7,
        distanceKm: 0.8,
        rate: 800,
      ),
      AvailableWorker(
        id: 2,
        name: 'Vijay Singh',
        skill: Skill.mason,
        rating: 4.4,
        distanceKm: 2,
        rate: 750,
      ),
      AvailableWorker(
        id: 3,
        name: 'Kiran Desai',
        skill: Skill.mason,
        rating: 4.2,
        distanceKm: 3,
        rate: 780,
        freeToday: false,
      ),
      AvailableWorker(
        id: 4,
        name: 'Babu Rao',
        skill: Skill.helper,
        rating: 4.1,
        distanceKm: 1.1,
        rate: 550,
      ),
      AvailableWorker(
        id: 5,
        name: 'Salim Khan',
        skill: Skill.helper,
        rating: 4.5,
        distanceKm: 2.4,
        rate: 600,
      ),
      AvailableWorker(
        id: 6,
        name: 'Gopal Nair',
        skill: Skill.painter,
        rating: 4.6,
        distanceKm: 1.9,
        rate: 700,
      ),
      AvailableWorker(
        id: 7,
        name: 'Imran Shaikh',
        skill: Skill.painter,
        rating: 4.0,
        distanceKm: 3.8,
        rate: 650,
        freeToday: false,
      ),
      AvailableWorker(
        id: 8,
        name: 'Harish Gowda',
        skill: Skill.carpenter,
        rating: 4.8,
        distanceKm: 2.7,
        rate: 900,
      ),
      AvailableWorker(
        id: 9,
        name: 'Rajesh Mishra',
        skill: Skill.electrician,
        rating: 4.5,
        distanceKm: 1.5,
        rate: 950,
      ),
      AvailableWorker(
        id: 10,
        name: 'Deepak Chavan',
        skill: Skill.plumber,
        rating: 4.3,
        distanceKm: 2.2,
        rate: 850,
      ),
    ];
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
