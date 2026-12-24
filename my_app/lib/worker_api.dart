import 'account_api.dart';
import 'http_backend.dart';
import 'models.dart';

/// Worker profile calls the backend must provide.
///
/// Implementations throw on failure; [AppState] rolls the change back.
abstract class WorkerApi {
  Future<void> updateAvailability({required bool available});
  Future<void> updateSkills(Set<Skill> skills);
}

/// Stand-in until a backend exists: every call succeeds immediately.
class DemoWorkerApi implements WorkerApi {
  const DemoWorkerApi();

  @override
  Future<void> updateAvailability({required bool available}) async {}

  @override
  Future<void> updateSkills(Set<Skill> skills) async {}
}

/// The worker's own record as the server holds it.
class WorkerServerProfile {
  const WorkerServerProfile({
    required this.name,
    required this.skills,
    required this.available,
    required this.allowContact,
  });

  final String name;
  final Set<Skill> skills;
  final bool available;
  final bool allowContact;
}

/// Profile sync beyond availability and skills. Kept separate so a backend can
/// offer [WorkerApi] alone.
abstract class WorkerProfileApi {
  Future<WorkerServerProfile> fetchProfile();

  /// Only the fields given are changed. Location is both or neither.
  Future<void> updateProfile({
    String? name,
    bool? allowContact,
    double? latitude,
    double? longitude,
  });
}

class HttpWorkerApi implements WorkerApi, WorkerProfileApi {
  HttpWorkerApi(this.client);

  final BackendClient client;

  @override
  Future<void> updateAvailability({required bool available}) async {
    final res = await client.send(
      'POST',
      '/workers/me/availability',
      json: {'available': available},
    );
    if (res.status != 200) throw BackendClient.errorFor(res.status);
  }

  @override
  Future<void> updateSkills(Set<Skill> skills) async {
    final res = await client.send(
      'PUT',
      '/workers/me/skills',
      json: {
        'skillIds': [for (final s in skills) s.name],
      },
    );
    if (res.status != 200) throw BackendClient.errorFor(res.status);
  }

  @override
  Future<WorkerServerProfile> fetchProfile() async {
    final res = await client.send('GET', '/workers/me');
    final body = res.body;
    if (res.status != 200) throw BackendClient.errorFor(res.status);
    if (body is! Map) throw const AccountApiException(AccountError.failed);
    final ids = body['skillIds'];
    return WorkerServerProfile(
      name: body['name'] is String ? body['name'] as String : '',
      skills: {
        if (ids is List)
          for (final s in Skill.values)
            if (ids.contains(s.name)) s,
      },
      available: body['available'] == true,
      allowContact: body['allowContact'] != false,
    );
  }

  @override
  Future<void> updateProfile({
    String? name,
    bool? allowContact,
    double? latitude,
    double? longitude,
  }) async {
    final res = await client.send(
      'PUT',
      '/workers/me/profile',
      json: {
        'name': ?name,
        'allowContact': ?allowContact,
        'latitude': ?latitude,
        'longitude': ?longitude,
      },
    );
    if (res.status != 200) throw BackendClient.errorFor(res.status);
  }
}
