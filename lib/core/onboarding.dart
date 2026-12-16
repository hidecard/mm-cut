/// First-launch help flag: shown once, then only via the help
/// button. Persisted as a tiny marker file on native.
library;

abstract class OnboardingStore {
  Future<bool> hasSeenHelp();
  Future<void> markHelpSeen();
}

class InMemoryOnboardingStore implements OnboardingStore {
  InMemoryOnboardingStore({bool seen = false}) : _seen = seen;
  bool _seen;

  @override
  Future<bool> hasSeenHelp() async => _seen;

  @override
  Future<void> markHelpSeen() async => _seen = true;
}
