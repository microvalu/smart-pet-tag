import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/services/postmortem_log_service.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/widgets/app_snackbars.dart';

/// Read-only viewer for a parsed post-mortem log.
///
/// Renders boot/ring stats at the top, a vertically-scrolling list of
/// entries below, and a copy-to-clipboard action so a field tester can
/// paste the log into a GitHub issue. The on-disk file path (if known)
/// is shown so the user can grab the .log via Files app for sharing.
class PostMortemViewerScreen extends StatelessWidget {
  final PostMortemFile log;
  final String petName;
  final File? sourceFile;

  const PostMortemViewerScreen({
    required this.log,
    required this.petName,
    this.sourceFile,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final formatter = PostMortemLogService();
    final renderedText = formatter.formatLogText(log);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        title: Text('$petName tag logs', style: AppTextStyles.appBarTitle),
        actions: [
          IconButton(
            tooltip: 'Copy to clipboard',
            icon: const Icon(Icons.copy_rounded),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: renderedText));
              if (context.mounted) {
                AppSnackBars.showSuccess(context, 'Log copied to clipboard');
              }
            },
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(log: log, sourceFile: sourceFile),
          const Divider(height: 1),
          Expanded(child: _EntryList(entries: log.entries)),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final PostMortemFile log;
  final File? sourceFile;

  const _Header({required this.log, required this.sourceFile});

  @override
  Widget build(BuildContext context) {
    final h = log.header;
    final fillPct = h.ringCapacity == 0
        ? 0
        : ((h.entryCount / h.ringCapacity) * 100).round();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        UiConfig.paddingLarge,
        UiConfig.paddingMedium,
        UiConfig.paddingLarge,
        UiConfig.paddingMedium,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _Stat(label: 'Boot', value: '#${h.bootCount}'),
              const SizedBox(width: UiConfig.paddingLarge),
              _Stat(
                label: 'Entries',
                value: '${h.entryCount}/${h.ringCapacity}  ($fillPct%)',
              ),
              const SizedBox(width: UiConfig.paddingLarge),
              _Stat(label: 'Format', value: 'v${h.version}'),
            ],
          ),
          if (log.isVersionMismatch) ...[
            const SizedBox(height: UiConfig.paddingSmall),
            Text(
              'Format v${h.version} — app expects v${BleConfig.postMortemFormatVersion}. '
              'Showing best-effort parse.',
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.warning),
            ),
          ],
          if (sourceFile != null) ...[
            const SizedBox(height: UiConfig.paddingSmall),
            Text(
              sourceFile!.path,
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.textMuted,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String label;
  final String value;
  const _Stat({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: AppTextStyles.bodySmall.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
        Text(
          value,
          style: AppTextStyles.bodyMedium.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _EntryList extends StatelessWidget {
  final List<PostMortemEntry> entries;
  const _EntryList({required this.entries});

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(UiConfig.paddingLarge),
          child: Text(
            'No entries — the ring buffer was empty when the tag was last read. '
            'This is normal for a freshly-formatted tag.',
            textAlign: TextAlign.center,
            style: AppTextStyles.bodyMedium,
          ),
        ),
      );
    }
    return ListView.separated(
      itemCount: entries.length,
      separatorBuilder: (_, _) =>
          const Divider(height: 1, color: AppColors.divider),
      itemBuilder: (_, i) => _EntryTile(entry: entries[i]),
    );
  }
}

class _EntryTile extends StatelessWidget {
  final PostMortemEntry entry;
  const _EntryTile({required this.entry});

  @override
  Widget build(BuildContext context) {
    final tSec = (entry.millisAtWrite / 1000).toStringAsFixed(2);
    final wall = entry.wallTime?.toIso8601String();

    final messageColor = entry.isPreFault
        ? AppColors.error
        : entry.isBootMarker
            ? AppColors.primary
            : AppColors.textPrimary;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: UiConfig.paddingLarge,
        vertical: UiConfig.paddingSmall,
      ),
      color: entry.isBootMarker
          ? AppColors.primary.withValues(alpha: 0.04)
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'T+${tSec}s',
                style: AppTextStyles.bodySmall.copyWith(
                  fontFamily: 'monospace',
                  color: AppColors.textMuted,
                ),
              ),
              if (wall != null) ...[
                const SizedBox(width: UiConfig.paddingSmall),
                Expanded(
                  child: Text(
                    wall,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.textMuted,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
              if (entry.isBootMarker)
                const _Tag(label: 'BOOT', color: AppColors.primary),
              if (entry.isPreFault) ...[
                const SizedBox(width: UiConfig.paddingSlim),
                const _Tag(label: 'FAULT', color: AppColors.error),
              ],
            ],
          ),
          const SizedBox(height: 2),
          Text(
            entry.message,
            style: AppTextStyles.bodyMedium.copyWith(
              fontFamily: 'monospace',
              color: messageColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  final String label;
  final Color color;
  const _Tag({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: AppTextStyles.axisLabel.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
