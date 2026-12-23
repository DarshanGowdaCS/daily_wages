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
