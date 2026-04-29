import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';

/// Circular pet avatar that doubles as the daily **Motion Index** ring.
///
/// When [progress] is null, the widget renders a solid coloured border
/// (legacy behaviour, used elsewhere in the app). When [progress] is
/// supplied (0..1), the border becomes a two-tone arc — a faint track
/// for the unfilled portion and [progressColor] for the filled portion —
/// so identity, score visualisation, and score number can all live in a
/// single hero element.
class ProfilePhotoRing extends StatelessWidget {
  final String? imagePath;
  final String fallbackText;
  final double size;
  final Color ringColor;
  final double ringWidth;
  final VoidCallback? onEditTap;

  /// Optional 0..1 fraction. Drawing an arc instead of a solid ring.
  final double? progress;

  /// Colour of the filled arc when [progress] is provided.
  final Color progressColor;

  const ProfilePhotoRing({
    required this.fallbackText,
    super.key,
    this.imagePath,
    this.size = 140,
    this.ringColor = AppColors.ring,
    this.ringWidth = 4,
    this.onEditTap,
    this.progress,
    this.progressColor = AppColors.activityIndex,
  });

  @override
  Widget build(BuildContext context) {
    final outer = size + ringWidth * 2;

    return SizedBox(
      width: outer,
      height: outer,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (progress != null)
            SizedBox.expand(
              child: CustomPaint(
                painter: _RingProgressPainter(
                  progress: progress!.clamp(0.0, 1.0),
                  trackColor: AppColors.divider,
                  fillColor: progressColor,
                  strokeWidth: ringWidth,
                ),
              ),
            )
          else
            Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: ringColor, width: ringWidth),
              ),
            ),

          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.all(ringWidth + 2),
              child: ClipOval(child: SizedBox.expand(child: _buildImage())),
            ),
          ),

          if (onEditTap != null)
            Positioned(
              right: 0,
              bottom: 0,
              child: GestureDetector(
                onTap: onEditTap,
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.background, width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.1),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: const Icon(Icons.edit, color: Colors.white, size: 16),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildImage() {
    if (imagePath != null && File(imagePath!).existsSync()) {
      return Image.file(File(imagePath!), fit: BoxFit.cover);
    }

    return Container(
      color: AppColors.primaryLight,
      child: Center(
        child: Text(
          fallbackText.isNotEmpty ? fallbackText[0].toUpperCase() : '?',
          style: TextStyle(
            fontSize: size * 0.4,
            fontWeight: FontWeight.bold,
            color: AppColors.primary,
          ),
        ),
      ),
    );
  }
}

class _RingProgressPainter extends CustomPainter {
  final double progress;
  final Color trackColor;
  final Color fillColor;
  final double strokeWidth;

  _RingProgressPainter({
    required this.progress,
    required this.trackColor,
    required this.fillColor,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final center = rect.center;
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;

    final track = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, track);

    if (progress <= 0) return;

    final fill = Paint()
      ..color = fillColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * progress,
      false,
      fill,
    );
  }

  @override
  bool shouldRepaint(covariant _RingProgressPainter old) =>
      old.progress != progress ||
      old.fillColor != fillColor ||
      old.trackColor != trackColor ||
      old.strokeWidth != strokeWidth;
}
