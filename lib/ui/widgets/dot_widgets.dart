import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';

/// Horizontal dotted divider replacing solid rules.
class DottedDivider extends StatelessWidget {
  const DottedDivider({
    super.key,
    this.color = AppColors.hairline,
    this.height = 1,
  });

  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _DottedLinePainter(color: color)),
    );
  }
}

class _DottedLinePainter extends CustomPainter {
  _DottedLinePainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    const step = 6.0;
    for (var x = 1.0; x < size.width; x += step) {
      canvas.drawCircle(Offset(x, size.height / 2), 1.0, p);
    }
  }

  @override
  bool shouldRepaint(covariant _DottedLinePainter old) => old.color != color;
}

/// Progress bar made of discrete dots.
class DottedProgressBar extends StatelessWidget {
  const DottedProgressBar({
    super.key,
    required this.progress,
    this.dotCount = 24,
    this.activeColor = AppColors.textPrimary,
    this.dotSize = 5,
  });

  final double progress;
  final int dotCount;
  final Color activeColor;
  final double dotSize;

  @override
  Widget build(BuildContext context) {
    final filled = (progress.clamp(0.0, 1.0) * dotCount).round();
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (var i = 0; i < dotCount; i++)
          Container(
            width: dotSize,
            height: dotSize,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i < filled ? activeColor : const Color(0xFF222222),
            ),
          ),
      ],
    );
  }
}

/// Faint dot-grid background for empty states ("--", "No data yet").
class DotGridPlaceholder extends StatelessWidget {
  const DotGridPlaceholder({
    super.key,
    required this.message,
    this.height = 130,
  });

  final String message;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _DotGridBgPainter(),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: AppColors.hairline),
            ),
            child: Text(
              message,
              style: AppText.monoLabel(
                color: AppColors.textSecondary,
                size: 11,
                spacing: 0.8,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}

class _DotGridBgPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0xFF1D1D1D);
    const gap = 14.0;
    for (var y = gap / 2; y < size.height; y += gap) {
      for (var x = gap / 2; x < size.width; x += gap) {
        canvas.drawCircle(Offset(x, y), 1.1, p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Small dotted sparkline for Today metric tiles.
class DotSparkline extends StatelessWidget {
  const DotSparkline({
    super.key,
    required this.values,
    this.height = 24,
    this.highlightPeak = false,
  });

  final List<double> values;
  final double height;
  final bool highlightPeak;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _DotSparklinePainter(
          values: values,
          highlightPeak: highlightPeak,
        ),
      ),
    );
  }
}

class _DotSparklinePainter extends CustomPainter {
  _DotSparklinePainter({
    required this.values,
    required this.highlightPeak,
  });

  final List<double> values;
  final bool highlightPeak;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) {
      final dim = Paint()..color = const Color(0xFF242424);
      for (var i = 0; i < 14; i++) {
        final x = (size.width / 13) * i;
        canvas.drawCircle(Offset(x, size.height * 0.6), 1.6, dim);
      }
      return;
    }

    final minV = values.reduce(math.min);
    final maxV = values.reduce(math.max);
    final span = math.max(1e-6, maxV - minV);
    final peakIdx = values.indexOf(maxV);

    final normalPaint = Paint()..color = AppColors.textPrimary;
    final peakPaint = Paint()..color = AppColors.nothingRed;

    final n = values.length;
    for (var i = 0; i < n; i++) {
      final x = n == 1 ? size.width / 2 : (size.width - 6) * (i / (n - 1)) + 3;
      final norm = (values[i] - minV) / span;
      final y = (size.height - 4) - norm * (size.height - 8);
      final isPeak = highlightPeak && i == peakIdx;
      canvas.drawCircle(
        Offset(x, y),
        isPeak ? 2.8 : 1.9,
        isPeak ? peakPaint : normalPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DotSparklinePainter old) =>
      old.values != values || old.highlightPeak != highlightPeak;
}

class DotBarBucket {
  const DotBarBucket({
    required this.label,
    required this.tooltip,
    required this.value,
    required this.color,
  });

  final String label;
  final String tooltip;
  final double value;
  final Color color;
}

/// Interactive dot-matrix column bar chart with hover crosshair & Space Mono tooltip.
class DotBarChart extends StatefulWidget {
  const DotBarChart({
    super.key,
    required this.buckets,
    required this.maxValue,
    this.height = 220,
    this.goalValue,
  });

  final List<DotBarBucket> buckets;
  final double maxValue;
  final double height;
  final double? goalValue;

  @override
  State<DotBarChart> createState() => _DotBarChartState();
}

class _DotBarChartState extends State<DotBarChart> {
  int? _hoverIdx;

  void _updateHover(Offset localPos, double width) {
    if (widget.buckets.isEmpty) return;
    final idx = ((localPos.dx / width) * widget.buckets.length)
        .floor()
        .clamp(0, widget.buckets.length - 1);
    if (_hoverIdx != idx) {
      setState(() => _hoverIdx = idx);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_hoverIdx != null &&
            _hoverIdx! >= 0 &&
            _hoverIdx! < widget.buckets.length)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: AppColors.cardElevated,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: AppColors.hairlineStrong),
              ),
              child: Text(
                widget.buckets[_hoverIdx!].tooltip,
                style: AppText.monoLabel(
                  color: AppColors.textPrimary,
                  size: 10,
                  spacing: 0.6,
                ),
              ),
            ),
          )
        else
          const SizedBox(height: 30),
        LayoutBuilder(
          builder: (context, constraints) {
            return MouseRegion(
              onHover: (e) => _updateHover(e.localPosition, constraints.maxWidth),
              onExit: (_) => setState(() => _hoverIdx = null),
              child: GestureDetector(
                onTapDown: (d) =>
                    _updateHover(d.localPosition, constraints.maxWidth),
                onHorizontalDragUpdate: (d) =>
                    _updateHover(d.localPosition, constraints.maxWidth),
                child: SizedBox(
                  height: widget.height,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _DotBarChartPainter(
                      buckets: widget.buckets,
                      maxValue: math.max(1.0, widget.maxValue),
                      goalValue: widget.goalValue,
                      hoverIdx: _hoverIdx,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (final b in widget.buckets)
              Expanded(
                child: Text(
                  b.label,
                  textAlign: TextAlign.center,
                  style: AppText.monoLabel(
                    color: AppColors.textMuted,
                    size: 9,
                    spacing: 0.2,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _DotBarChartPainter extends CustomPainter {
  _DotBarChartPainter({
    required this.buckets,
    required this.maxValue,
    this.goalValue,
    this.hoverIdx,
  });

  final List<DotBarBucket> buckets;
  final double maxValue;
  final double? goalValue;
  final int? hoverIdx;

  @override
  void paint(Canvas canvas, Size size) {
    if (buckets.isEmpty) return;

    // Dotted horizontal gridlines.
    final gridPaint = Paint()..color = const Color(0xFF222222);
    for (var g = 1; g <= 3; g++) {
      final y = size.height * (g / 4);
      for (var x = 0.0; x < size.width; x += 6) {
        canvas.drawCircle(Offset(x, y), 0.9, gridPaint);
      }
    }

    // Optional goal line in faint white dots.
    if (goalValue != null && goalValue! > 0 && goalValue! <= maxValue) {
      final gy = size.height - (goalValue! / maxValue) * size.height;
      final goalPaint = Paint()..color = const Color(0xFF555555);
      for (var x = 0.0; x < size.width; x += 8) {
        canvas.drawCircle(Offset(x, gy), 1.1, goalPaint);
      }
    }

    final colW = size.width / buckets.length;
    const dotStepY = 8.0;
    final maxDots = math.max(1, (size.height / dotStepY).floor());
    final dotR = math.min(3.2, math.max(1.8, colW * 0.24));

    // Crosshair for hovered column.
    if (hoverIdx != null && hoverIdx! >= 0 && hoverIdx! < buckets.length) {
      final hx = colW * hoverIdx! + colW / 2;
      final crossPaint = Paint()
        ..color = AppColors.hairlineStrong
        ..strokeWidth = 1;
      canvas.drawLine(Offset(hx, 0), Offset(hx, size.height), crossPaint);
    }

    final emptyDotPaint = Paint()..color = const Color(0xFF1A1A1A);
    for (var i = 0; i < buckets.length; i++) {
      final b = buckets[i];
      final cx = colW * i + colW / 2;
      final filled = ((b.value / maxValue).clamp(0.0, 1.0) * maxDots).round();
      final activePaint = Paint()
        ..color = (hoverIdx == i) ? AppColors.nothingRed : b.color;

      for (var row = 0; row < maxDots; row++) {
        final y = size.height - (row * dotStepY + dotStepY / 2);
        if (row < filled) {
          canvas.drawCircle(Offset(cx, y), dotR, activePaint);
        } else if (i == hoverIdx) {
          canvas.drawCircle(Offset(cx, y), dotR * 0.65, emptyDotPaint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotBarChartPainter old) =>
      old.buckets != buckets ||
      old.maxValue != maxValue ||
      old.hoverIdx != hoverIdx;
}
