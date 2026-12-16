import 'package:material_ui/material_ui.dart';

enum AppLanguage {
  hindi('हिन्दी', 'Hindi'),
  english('English', ''),
  tamil('தமிழ்', 'Tamil'),
  telugu('తెలుగు', 'Telugu'),
  kannada('ಕನ್ನಡ', 'Kannada'),
  marathi('मराठी', 'Marathi'),
  bengali('বাংলা', 'Bengali'),
  gujarati('ગુજરાતી', 'Gujarati');

  const AppLanguage(this.native, this.latin);
  final String native;
  final String latin;
}

enum UserRole { worker, business }

enum Skill {
  mason('🧱', 'Mason', 'राजमिस्त्री'),
  carpenter('🔨', 'Carpenter', 'बढ़ई'),
  painter('🎨', 'Painter', 'पेंटर'),
  helper('🏗️', 'Helper', 'मज़दूर'),
  electrician('⚡', 'Electrician', 'इलेक्ट्रीशियन'),
  plumber('🚰', 'Plumber', 'प्लंबर'),
  farm('🌾', 'Farm', 'खेती'),
  loading('🚚', 'Loading', 'लोडिंग'),
  cleaning('🧹', 'Cleaning', 'सफ़ाई'),
  other('➕', 'Other', 'अन्य');

  const Skill(this.emoji, this.en, this.hi);
  final String emoji;
  final String en;
  final String hi;

  String label(AppLanguage language) => language == AppLanguage.hindi ? hi : en;

  static const workerOptions = [
    mason,
    carpenter,
    painter,
    helper,
    electrician,
    plumber,
    farm,
    loading,
    cleaning,
  ];

  static const jobOptions = [
    mason,
    carpenter,
    painter,
    helper,
    electrician,
    plumber,
    farm,
    loading,
    other,
  ];

  // Typical daily wage range in rupees, shown as a hint when posting a job.
  (int, int) get marketRate => switch (this) {
    mason => (750, 900),
    carpenter => (800, 1000),
    painter => (650, 850),
    helper => (500, 650),
    electrician => (800, 1100),
    plumber => (750, 1000),
    farm => (400, 600),
    loading => (500, 700),
    cleaning => (400, 550),
    other => (500, 800),
  };
}

enum ApplicationStatus { waiting, accepted, full }

enum ApplicantStatus { pending, hired, rejected }

enum Attendance { expected, reached, absent }

enum Facility {
  lunch('🍛', 'Lunch'),
  stay('🏠', 'Stay'),
  travel('🚌', 'Travel');

  const Facility(this.emoji, this.label);
  final String emoji;
  final String label;
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

DateTime today() => DateUtils.dateOnly(DateTime.now());

DateTime tomorrow() {
  final t = today();
  return DateTime(t.year, t.month, t.day + 1);
}

String dayLabel(DateTime date) {
  final d = DateUtils.dateOnly(date);
  if (d == today()) return 'Today';
  if (d == tomorrow()) return 'Tomorrow';
  return '${d.day} ${_months[d.month - 1]}';
}

String formatTime(TimeOfDay t) {
  final h = t.hourOfPeriod == 0 ? 12 : t.hourOfPeriod;
  final m = t.minute.toString().padLeft(2, '0');
  return '$h:$m ${t.period == DayPeriod.am ? 'AM' : 'PM'}';
}

String formatRupees(int amount) {
  final s = amount.toString();
  if (s.length <= 3) return '₹$s';
  final last3 = s.substring(s.length - 3);
  var rest = s.substring(0, s.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '₹${parts.join(',')},$last3';
}

/// A job visible to workers.
class Job {
  const Job({
    required this.id,
    required this.skill,
    required this.business,
    required this.distanceKm,
    required this.wage,
    required this.needed,
    required this.date,
    required this.start,
    required this.end,
    required this.address,
    this.rating,
    this.lunch = false,
    this.verified = true,
  });

  final int id;
  final Skill skill;
  final String business;
  final double distanceKm;
  final double? rating;
  final int wage;
  final int needed;
  final DateTime date;
  final TimeOfDay start;
  final TimeOfDay end;
  final String address;
  final bool lunch;
  final bool verified;

  String get title => '${skill.en} needed';
  String get timeRange => '${formatTime(start)} – ${formatTime(end)}';
}

class JobApplication {
  JobApplication(this.job, this.status);

  final Job job;
  ApplicationStatus status;
  String? checkedInAt;
}

/// One line in the worker's earnings list.
class WorkRecord {
  WorkRecord({
    required this.skill,
    required this.title,
    required this.when,
    required this.amount,
    this.days = 1,
    this.paid = true,
  });

  final Skill? skill;
  final String title;
  final String when;
  final int amount;
  final int days;
  bool paid;
  bool reported = false;
}

class Applicant {
  Applicant({
    required this.id,
    required this.name,
    required this.rating,
    required this.jobs,
    required this.distanceKm,
    this.verified = true,
    this.status = ApplicantStatus.pending,
    this.attendance = Attendance.expected,
    this.reachedAt,
  });

  final int id;
  final String name;
  final double rating;
  final int jobs;
  final double distanceKm;
  final bool verified;
  ApplicantStatus status;
  Attendance attendance;
  String? reachedAt;
  bool paid = false;
  bool reported = false;
  int? givenRating;

  bool get isNew => jobs < 10;
  String get shortName {
    final parts = name.split(' ');
    return parts.length < 2 ? name : '${parts.first} ${parts.last[0]}.';
  }
}

/// A job posted by the business.
class PostedJob {
  PostedJob({
    required this.id,
    required this.skill,
    required this.count,
    required this.pay,
    required this.date,
    required this.start,
    required this.address,
    this.facilities = const {},
    this.notes = '',
    List<Applicant>? applicants,
  }) : applicants = applicants ?? [];

  final int id;
  final Skill skill;
  final int count;
  final int pay;
  final DateTime date;
  final TimeOfDay start;
  final String address;
  final Set<Facility> facilities;
  final String notes;
  final List<Applicant> applicants;

  bool get isToday => DateUtils.isSameDay(date, DateTime.now());
  int get hiredCount =>
      applicants.where((a) => a.status == ApplicantStatus.hired).length;
  int get appliedCount => applicants.length;
  String get when => '${dayLabel(date)} ${formatTime(start)}';
}

class AvailableWorker {
  AvailableWorker({
    required this.id,
    required this.name,
    required this.skill,
    required this.rating,
    required this.distanceKm,
    required this.rate,
    this.freeToday = true,
  });

  final int id;
  final String name;
  final Skill skill;
  final double rating;
  final double distanceKm;
  final int rate;
  final bool freeToday;
  bool invited = false;
}
