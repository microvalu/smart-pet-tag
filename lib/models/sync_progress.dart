/// Enum representing the current state of data synchronization.
enum SyncStatus {
  /// No sync operation in progress.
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

/// Model tracking the progress and state of data synchronization.
class SyncProgress {
  /// Current sync status.
  final SyncStatus status;

  /// Number of records synced so far.
  final int recordsSynced;

  /// Total number of records expected.
  final int totalRecords;

  /// Error message if sync failed. Null if no error.
  final String? errorMessage;

  /// Timestamp when sync started.
  final DateTime? startTime;

  /// Timestamp when sync completed/failed/cancelled.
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

  /// Gets progress percentage (0.0 to 1.0).
  double get progress {
    if (totalRecords == 0) return 0.0;
    return recordsSynced / totalRecords;
  }

  /// Gets progress percentage as integer (0 to 100).
  int get progressPercent {
    return (progress * 100).round().clamp(0, 100);
  }

  /// Checks if sync is currently in progress.
  bool get isInProgress {
    return status == SyncStatus.connecting || status == SyncStatus.syncing;
  }

  /// Checks if sync completed successfully.
  bool get isComplete {
    return status == SyncStatus.completed;
  }

  /// Checks if sync failed.
  bool get hasError {
    return status == SyncStatus.error;
  }

  /// Gets sync duration if start and end times are available.
  Duration? get duration {
    if (startTime != null && endTime != null) {
      return endTime!.difference(startTime!);
    }
    return null;
  }

  /// Creates initial progress state (idle).
  factory SyncProgress.idle() {
    return SyncProgress(status: SyncStatus.idle);
  }

  /// Creates connecting progress state.
  factory SyncProgress.connecting() {
    return SyncProgress(
      status: SyncStatus.connecting,
      startTime: DateTime.now(),
    );
  }

  /// Creates syncing progress state.
  factory SyncProgress.syncing({
    required int recordsSynced,
    required int totalRecords,
    DateTime? startTime,
  }) {
    return SyncProgress(
      status: SyncStatus.syncing,
      recordsSynced: recordsSynced,
      totalRecords: totalRecords,
      startTime: startTime ?? DateTime.now(),
    );
  }

  /// Creates completed progress state.
  factory SyncProgress.completed({
    required int recordsSynced,
    required int totalRecords,
    DateTime? startTime,
  }) {
    return SyncProgress(
      status: SyncStatus.completed,
      recordsSynced: recordsSynced,
      totalRecords: totalRecords,
      startTime: startTime,
      endTime: DateTime.now(),
    );
  }

  /// Creates error progress state.
  factory SyncProgress.error({
    required String errorMessage,
    DateTime? startTime,
  }) {
    return SyncProgress(
      status: SyncStatus.error,
      errorMessage: errorMessage,
      startTime: startTime,
      endTime: DateTime.now(),
    );
  }

  /// Creates cancelled progress state.
  factory SyncProgress.cancelled({DateTime? startTime}) {
    return SyncProgress(
      status: SyncStatus.cancelled,
      startTime: startTime,
      endTime: DateTime.now(),
    );
  }

  /// Creates a copy of this progress with optionally updated fields.
  SyncProgress copyWith({
    SyncStatus? status,
    int? recordsSynced,
    int? totalRecords,
    String? errorMessage,
    DateTime? startTime,
    DateTime? endTime,
  }) {
    return SyncProgress(
      status: status ?? this.status,
      recordsSynced: recordsSynced ?? this.recordsSynced,
      totalRecords: totalRecords ?? this.totalRecords,
      errorMessage: errorMessage ?? this.errorMessage,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
    );
  }

  @override
  String toString() {
    return 'SyncProgress(status: $status, progress: $progressPercent%, records: $recordsSynced/$totalRecords)';
  }
}
