import 'dart:async';
import 'package:flutter/material.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/services/ble_service.dart';

/// Debug popup that shows raw and parsed `HourRecord` v4 data from the tag.
class DebugTagDataPopup extends StatefulWidget {
  final BleService bleService;

  const DebugTagDataPopup({required this.bleService, super.key});

  /// Shows the debug popup as a modal.
  static Future<void> show(BuildContext context, BleService bleService) {
    return showDialog<void>(
      context: context,
      builder: (context) => DebugTagDataPopup(bleService: bleService),
    );
  }

  @override
  State<DebugTagDataPopup> createState() => _DebugTagDataPopupState();
}

class _DebugTagDataPopupState extends State<DebugTagDataPopup> {
  final List<Map<String, dynamic>> _entries = [];
  StreamSubscription<Map<String, dynamic>>? _subscription;
  bool _isReading = false;
  String? _readError;

  @override
  void initState() {
    super.initState();
    _entries.addAll(widget.bleService.lastTagDataDebugEntries);
    _subscription = widget.bleService.tagDataDebugStream.listen((entry) {
      if (mounted) {
        setState(() => _entries.add(entry));
      }
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  void _clear() {
    widget.bleService.clearTagDataDebug();
    setState(() {
      _entries.clear();
      _readError = null;
    });
  }

  Future<void> _readFromTag() async {
    if (!widget.bleService.isConnected ||
        !widget.bleService.hasRomDataCharacteristic) {
      return;
    }
    setState(() {
      _isReading = true;
      _readError = null;
    });
    try {
      // ROM tags send data via notifications only; one-shot read() returns
      // cached value (often the end marker). Trigger sync so tag pushes real data.
      final triggered = await widget.bleService.triggerRomDataRequest();
      if (mounted) {
        setState(() => _isReading = false);
        if (!triggered) {
          _readError = 'Could not send sync request';
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isReading = false;
          _readError = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final canReadFromTag =
        widget.bleService.isConnected &&
        widget.bleService.hasRomDataCharacteristic;

    return Dialog(
      backgroundColor: AppColors.background,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400, maxHeight: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(
                children: [
                  const Icon(
                    Icons.bug_report,
                    color: AppColors.primary,
                    size: 24,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Tag → App data',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  if (canReadFromTag)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: TextButton.icon(
                        onPressed: _isReading ? null : _readFromTag,
                        icon: _isReading
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.download, size: 18),
                        label: Text(_isReading ? 'Reading…' : 'Read from tag'),
                      ),
                    ),
                  TextButton(
                    onPressed: _entries.isEmpty ? null : _clear,
                    child: const Text('Clear'),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                    color: AppColors.textSecondary,
                  ),
                ],
              ),
            ),
            if (_readError != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  _readError!,
                  style: const TextStyle(color: AppColors.error, fontSize: 12),
                ),
              ),
            const Divider(height: 1),
            Flexible(
              child: _entries.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              canReadFromTag
                                  ? 'Tap "Read from tag" or start a sync to see HourRecord payloads.'
                                  : 'No data yet. Connect to a tag and use "Read from tag" or start a sync.',
                              style: const TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 14,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      itemCount: _entries.length,
                      itemBuilder: (context, index) {
                        final e = _entries[index];
                        final type = e['type'] as String?;
                        if (type == 'hour_record') {
                          return _HourRecordCard(
                            time: e['time'] as String? ?? '',
                            raw: e['raw'] as String? ?? '',
                            parsed: e['parsed'] as String?,
                            isEndMarker: e['isEndMarker'] as bool? ?? false,
                          );
                        }
                        final time = e['time'] as String? ?? '';
                        final raw = e['raw'] as String? ?? '';
                        final timeShort = time.length > 19
                            ? time.substring(11, 19)
                            : time;
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: AppColors.divider,
                                width: 1,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  timeShort,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textMuted,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                SelectableText(
                                  raw,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontFamily: 'monospace',
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HourRecordCard extends StatelessWidget {
  const _HourRecordCard({
    required this.time,
    required this.raw,
    required this.parsed,
    required this.isEndMarker,
  });

  final String time;
  final String raw;
  final String? parsed;
  final bool isEndMarker;

  @override
  Widget build(BuildContext context) {
    final timeShort = time.length > 19 ? time.substring(11, 19) : time;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isEndMarker ? AppColors.textMuted : AppColors.primary,
            width: 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  timeShort,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textMuted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: isEndMarker
                        ? AppColors.textMuted
                        : AppColors.primary,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    isEndMarker ? 'END' : 'HourRecord',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            if (parsed != null && !isEndMarker) ...[
              const SizedBox(height: 6),
              Text(
                parsed!,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
            const SizedBox(height: 4),
            SelectableText(
              raw,
              style: const TextStyle(
                fontSize: 10,
                fontFamily: 'monospace',
                color: AppColors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

