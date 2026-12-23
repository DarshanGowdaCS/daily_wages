import 'models.dart';

/// Where to look for workers. Only an approximate place: device coordinates
/// are rounded to about one kilometre and never saved.
class SearchArea {
  const SearchArea._(this.name, this.latitude, this.longitude, [this.label]);

  /// A place typed or picked by the user, e.g. "Sector 12".
  const SearchArea.named(String this.name)
    : latitude = null,
      longitude = null,
      label = null;

  factory SearchArea.near(double latitude, double longitude, {String? label}) =>
      SearchArea._(
        null,
        (latitude * 100).round() / 100,
        (longitude * 100).round() / 100,
        label,
      );

  final String? name;
  final double? latitude;
  final double? longitude;

  /// Locality found for the coordinates, for display only; never sent.
  final String? label;

  @override
  bool operator ==(Object other) =>
      other is SearchArea &&
      other.name == name &&
      other.latitude == latitude &&
      other.longitude == longitude &&
      other.label == label;

  @override
  int get hashCode => Object.hash(name, latitude, longitude, label);
}

/// Radii a business can search, smallest first. The first is the default.
const kSearchRadiiKm = [5, 10, 20];

/// One discovery request; maps to `POST /workers/search` with
/// `{skillIds, latitude, longitude, radiusKm, availableOnly: true,
/// matchMode: "ANY"}`. Coordinates come from [area], never hardcoded.
class WorkerQuery {
  const WorkerQuery({
    required this.area,
    required this.skills,
    this.radiusKm = 5,
  });

  final SearchArea area;

  /// Workers having ANY of these skills match.
  final List<Skill> skills;
  final int radiusKm;

  List<String> get skillIds => [for (final s in skills) s.name];
}

class WorkerPage {
  const WorkerPage(this.workers, {this.nextCursor});

  final List<AvailableWorker> workers;

  /// Pass to the next call; null when this was the last page.
  final String? nextCursor;
}

/// Worker discovery calls the backend must provide. Failures are thrown as
/// `AccountApiException` (network, sessionExpired, unavailable, failed).
///
/// Implementations must:
///  * authenticate every call with the business's session;
///  * return only workers who switched on "Available for Work" and who allow
///    being listed, and never a phone number or exact location;
///  * give approximate [AvailableWorker.distanceKm] computed on the server;
///  * validate the skill ids, match workers having ANY of them within
///    [WorkerQuery.radiusKm], and list each worker once;
///  * treat availability older than the server's freshness window as off;
///  * order results by: most matching skills, then primary-skill match, then
///    distance, and keep that order across pages;
///  * may set [AvailableWorker.approximatePosition] to a coarse (about 1 km)
///    cell, never a home location.
abstract class WorkerDirectory {
  /// Skill categories that currently have workers, in display order.
  Future<List<Skill>> fetchSkills();

  Future<WorkerPage> searchWorkers(
    WorkerQuery query, {
    String? cursor,
    int pageSize = 10,
  });
}

/// DEMO ONLY: the sample workers the app has always shipped with, so the
/// screens work before a backend exists. It ignores the search area's place
/// and reports the sample distances, filtered by the radius. Replace with a real [WorkerDirectory].
class DemoWorkerDirectory implements WorkerDirectory {
  DemoWorkerDirectory();

  /// Null when the worker does not exist; used by the demo contact service.
  bool? allowsContact(int workerId) {
    for (final w in _workers) {
      if (w.id == workerId) return w.allowContact;
    }
    return null;
  }

  @override
  Future<List<Skill>> fetchSkills() async => Skill.workerOptions;

  @override
  Future<WorkerPage> searchWorkers(
    WorkerQuery query, {
    String? cursor,
    int pageSize = 10,
  }) async {
    final wanted = query.skills.toSet();
    final matches =
        _workers
            .where(
              (w) =>
                  w.availableToday &&
                  w.distanceKm <= query.radiusKm &&
                  w.allSkills.any(wanted.contains),
            )
            .toList()
          ..sort((a, b) {
            final byCount = b
                .matchCount(wanted)
                .compareTo(a.matchCount(wanted));
            if (byCount != 0) return byCount;
            final byPrimary = (wanted.contains(a.skill) ? 0 : 1).compareTo(
              wanted.contains(b.skill) ? 0 : 1,
            );
            if (byPrimary != 0) return byPrimary;
            return a.distanceKm.compareTo(b.distanceKm);
          });
    final start = int.tryParse(cursor ?? '') ?? 0;
    final end = (start + pageSize).clamp(0, matches.length);
    return WorkerPage(
      matches.sublist(start.clamp(0, matches.length), end),
      nextCursor: end < matches.length ? '$end' : null,
    );
  }

  final _workers = <AvailableWorker>[
    AvailableWorker(
      id: 1,
      name: 'Mohan Lal',
      skill: Skill.mason,
      otherSkills: [Skill.helper],
      distanceKm: 0.8,
    ),
    AvailableWorker(
      id: 2,
      name: 'Vijay Singh',
      skill: Skill.mason,
      distanceKm: 2,
    ),
    AvailableWorker(
      id: 3,
      name: 'Kiran Desai',
      skill: Skill.mason,
      otherSkills: [Skill.painter],
      distanceKm: 3,
      availableToday: false,
    ),
    AvailableWorker(
      id: 4,
      name: 'Babu Rao',
      skill: Skill.helper,
      otherSkills: [Skill.loading],
      distanceKm: 1.1,
    ),
    AvailableWorker(
      id: 5,
      name: 'Salim Khan',
      skill: Skill.helper,
      distanceKm: 2.4,
      allowContact: false,
    ),
    AvailableWorker(
      id: 6,
      name: 'Gopal Nair',
      skill: Skill.painter,
      distanceKm: 1.9,
    ),
    AvailableWorker(
      id: 7,
      name: 'Imran Shaikh',
      skill: Skill.painter,
      distanceKm: 3.8,
      availableToday: false,
    ),
    AvailableWorker(
      id: 8,
      name: 'Harish Gowda',
      skill: Skill.carpenter,
      otherSkills: [Skill.painter],
      distanceKm: 2.7,
    ),
    AvailableWorker(
      id: 9,
      name: 'Rajesh Mishra',
      skill: Skill.electrician,
      distanceKm: 1.5,
    ),
    AvailableWorker(
      id: 10,
      name: 'Deepak Chavan',
      skill: Skill.plumber,
      otherSkills: [Skill.helper],
      distanceKm: 4.2,
    ),
    AvailableWorker(
      id: 11,
      name: 'Ganesh Patil',
      skill: Skill.farm,
      distanceKm: 8.5,
    ),
    AvailableWorker(
      id: 12,
      name: 'Lakshmi Devi',
      skill: Skill.cleaning,
      otherSkills: [Skill.helper],
      distanceKm: 6.3,
    ),
    AvailableWorker(
      id: 13,
      name: 'Ravi Teja',
      skill: Skill.loading,
      distanceKm: 12,
    ),
    AvailableWorker(
      id: 14,
      name: 'Sunil Verma',
      skill: Skill.electrician,
      otherSkills: [Skill.plumber],
      distanceKm: 18,
    ),
    AvailableWorker(
      id: 15,
      name: 'Mahesh Yadav',
      skill: Skill.carpenter,
      distanceKm: 27,
      availableToday: false,
    ),
  ];
}
