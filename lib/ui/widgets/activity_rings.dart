import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';

class ActivityRingSpec {
  const ActivityRingSpec({
    required this.label,
    required this.valueText,
    required this.goalText,
    required this.progress,
    required this.startColor,
    required this.endColor,
  });

  final String label;
  final String valueText;
  final String goalText;
  final double progress;
  final Color startColor;
  final Color endColor;
}

/// Nothing-style concentric dot-matrix rings: individual circles placed around
/// each circumference (outer active ring highlighted in Nothing red, inner
/// rings in monochrome white/grey, remaining dots dim).
class AppleActivityRingsCard extends StatelessWidget {
  const AppleActivityRingsCard({
    super.key,
    required this.rings,
    this.size = 164,
    this.onTap,
  });

  /// Ordered outer -> inner (Move/kcal, Steps, Sleep).
  final List<ActivityRingSpec> rings;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final avgPct = rings.isEmpty
        ? 0
        : (rings.map((r) => r.progress.clamp(0.0, 1.0)).reduce((a, b) => a + b) /
                rings.length *
                100)
            .round();

    // Monochrome + Nothing Red override for dot rings.
    Color colorForIndex(int idx) => switch (idx) {
          0 => AppColors.nothingRed,
          1 => AppColors.textPrimary,
          _ => AppColors.textSecondary,
        };

    return HairlineCard(
      onTap: onTap,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 330;
          final ringsWidget = TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: 1),
            duration: const Duration(milliseconds: 550),
            curve: Curves.easeOutCubic,
            builder: (context, anim, _) => SizedBox(
              width: size,
              height: size,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CustomPaint(
                    size: Size.square(size),
                    painter: _DotRingsPainter(
                      rings: rings,
                      anim: anim,
                      colorForIndex: colorForIndex,
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$avgPct%',
                        style: AppText.heroNumber(size: 24),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'DAILY RINGS',
                        style: AppText.monoLabel(
                          color: AppColors.textMuted,
                          size: 8.5,
                          spacing: 1.0,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );

          final legend = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'ACTIVITY & RECOVERY',
                style: AppText.monoLabel(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < rings.length; i++) ...[
                _RingLegendRow(
                  ring: rings[i],
                  dotColor: colorForIndex(i),
                ),
                if (i < rings.length - 1) const SizedBox(height: 10),
              ],
            ],
          );

          if (compact) {
            return Column(
              children: [
                ringsWidget,
                const SizedBox(height: 16),
                legend,
              ],
            );
          }

          return Row(
            children: [
              ringsWidget,
              const SizedBox(width: 20),
              Expanded(child: legend),
            ],
          );
        },
      ),
    );
  }
}

class _RingLegendRow extends StatelessWidget {
  const _RingLegendRow({required this.ring, required this.dotColor});

  final ActivityRingSpec ring;
  final Color dotColor;

  @override
  Widget build(BuildContext context) {
    final pct = (ring.progress.clamp(0.0, 2.0) * 100).round();
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: dotColor,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${ring.label.toUpperCase()}  $pct%',
                style: AppText.monoLabel(
                  color: AppColors.textSecondary,
                  size: 10,
                  spacing: 0.9,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                '${ring.valueText} / ${ring.goalText}',
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DotRingsPainter extends CustomPainter {
  _DotRingsPainter({
    required this.rings,
    required this.anim,
    required this.colorForIndex,
  });

  final List<ActivityRingSpec> rings;
  final double anim;
  final Color Function(int) colorForIndex;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const dotCounts = [36, 28, 20];
    const ringGap = 15.0;

    final dimPaint = Paint()..color = const Color(0xFF222222);

    for (var i = 0; i < rings.length && i < 3; i++) {
      final radius = (size.width / 2) - 8 - (i * ringGap);
      if (radius <= 12) continue;
      final count = dotCounts[i];
      final dotRadius = i == 0 ? 3.2 : (i == 1 ? 2.9 : 2.6);
      final progress = (rings[i].progress.clamp(0.0, 1.0)) * anim;
      final filledCount = (progress * count).round();

      final activePaint = Paint()..color = colorForIndex(i);

      for (var d = 0; d < count; d++) {
        final angle = -math.pi / 2 + (2 * math.pi * d / count);
        final pos = Offset(
          center.dx + radius * math.cos(angle),
          center.dy + radius * math.sin(angle),
        );
        canvas.drawCircle(
          pos,
          dotRadius,
          d < filledCount ? activePaint : dimPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotRingsPainter oldDelegate) =>
      oldDelegate.rings != rings || oldDelegate.anim != anim;
}
