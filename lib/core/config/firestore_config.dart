/// Firestore collection and field naming conventions.
///
/// Keeping these here avoids scattering magic strings across services.
abstract final class FirestoreConfig {
  /// Top-level collection for beta telemetry activity batches.
  static const String betaActivityCollection = 'beta_activity';

  /// Top-level collection for user profiles (if needed later).
  static const String usersCollection = 'users';
}
