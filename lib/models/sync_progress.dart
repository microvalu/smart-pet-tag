/// Synchronization operation status.
enum SyncStatus {
  /// No sync operation active.
  idle,

  /// Establishing connection to tag.
  connecting,

  /// Transferring data from tag.
  syncing,

  /// Sync completed successfully.
  completed,

  /// Sync failed with error.
  error,

  /// Sync cancelled by user.
  cancelled,
}

/// Tracks synchronization progress and state.
///
/// Provides status, progress percentage, timing, and error information
/// for data sync operations with pet tags.
class SyncProgress {
  /// Current synchronization status.
  final SyncStatus status;

  /// Number of records synced so far.
  final int recordsSynced;

  /// Total records expected to sync.
  final int totalRecords;

  /// Error description if sync failed.
  final String? errorMessage;

  /// Timestamp when sync started.
  final DateTime? startTime;

  /// Timestamp when sync ended.
  final DateTime? endTime;

  /// Creates a [SyncProgress] instance.
  SyncProgress({
    required this.status,
    this.recordsSynced = 0,
    this.totalRecords = 0,
    this.errorMessage,
    this.startTime,
    this.endTime,
  });

  /// Progress as decimal (0.0 to 1.0).
  double get progress => totalRecords == 0 ? 0.0 : recordsSynced / totalRecords;

  /// Progress as integer percentage (0 to 100).
  int get progressPercent => (progress * 100).round().clamp(0, 100);

  /// Whether sync is currently active.
  bool get isInProgress =>
      status == SyncStatus.connecting || status == SyncStatus.syncing;

  /// Whether sync completed successfully.
  bool get isComplete => status == SyncStatus.completed;

  /// Whether sync failed with error.
  bool get hasError => status == SyncStatus.error;

  /// Total sync duration if available.
  Duration? get duration => startTime != null && endTime != null
      ? endTime!.difference(startTime!)
      : null;

  /// Creates idle state.
  factory SyncProgress.idle() => SyncProgress(status: SyncStatus.idle);

  /// Creates connecting state.
  factory SyncProgress.connecting() =>
      SyncProgress(status: SyncStatus.connecting, startTime: DateTime.now());

  /// Creates syncing state with progress.
  factory SyncProgress.syncing({
    required int recordsSynced,
    required int totalRecords,
    DateTime? startTime,
  }) => SyncProgress(
    status: SyncStatus.syncing,
    recordsSynced: recordsSynced,
    totalRecords: totalRecords,
    startTime: startTime ?? DateTime.now(),
  );

  /// Creates completed state.
  factory SyncProgress.completed({
    required int recordsSynced,
    required int totalRecords,
    DateTime? startTime,
  }) => SyncProgress(
    status: SyncStatus.completed,
    recordsSynced: recordsSynced,
    totalRecords: totalRecords,
    startTime: startTime,
    endTime: DateTime.now(),
  );

  /// Creates error state.
  factory SyncProgress.error({
    required String errorMessage,
    DateTime? startTime,
  }) => SyncProgress(
    status: SyncStatus.error,
    errorMessage: errorMessage,
    startTime: startTime,
    endTime: DateTime.now(),
  );

  /// Creates cancelled state.
  factory SyncProgress.cancelled({DateTime? startTime}) => SyncProgress(
    status: SyncStatus.cancelled,
    startTime: startTime,
    endTime: DateTime.now(),
  );

  /// Creates copy with specified field overrides.
  SyncProgress copyWith({
    SyncStatus? status,
    int? recordsSynced,
    int? totalRecords,
    String? errorMessage,
    DateTime? startTime,
    DateTime? endTime,
  }) => SyncProgress(
    status: status ?? this.status,
    recordsSynced: recordsSynced ?? this.recordsSynced,
    totalRecords: totalRecords ?? this.totalRecords,
    errorMessage: errorMessage ?? this.errorMessage,
    startTime: startTime ?? this.startTime,
    endTime: endTime ?? this.endTime,
  );

  @override
  String toString() =>
      'SyncProgress('
      'status: $status, '
      'progress: $progressPercent%, '
      'records: $recordsSynced/$totalRecords)';
}
