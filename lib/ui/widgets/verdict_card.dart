import 'package:material_ui/material_ui.dart';

import '../../analytics/baselines.dart';
import '../../theme/app_theme.dart';

class VerdictCard extends StatelessWidget {
  const VerdictCard({
    super.key,
    required this.eval,
    required this.demoMode,
  });

  final BaselineEvaluation eval;
  final bool demoMode;

  @override
  Widget build(BuildContext context) {
    final (accent, badgeLabel, icon) = switch (eval.status) {
      BaselineStatus.optimal => (
          AppColors.teal,
          'OPTIMAL',
          Icons.verified_outlined,
        ),
      BaselineStatus.strain => (
          AppColors.amber,
          'STRAIN',
          Icons.bolt_outlined,
        ),
      BaselineStatus.illnessWatch => (
          AppColors.coral,
          'ILLNESS WATCH',
          Icons.health_and_safety_outlined,
        ),
      BaselineStatus.learning => (
          AppColors.deepBlue,
          'CALIBRATING',
          Icons.auto_graph_outlined,
        ),
    };

    return HairlineCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(height: 3, color: accent),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, color: accent, size: 16),
                    const SizedBox(width: 7),
                    Text(
                      badgeLabel,
                      style: TextStyle(
                        color: accent,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.9,
                      ),
                    ),
                    const Spacer(),
                    if (demoMode)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.cardElevated,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: AppColors.hairline),
                        ),
                        child: const Text(
                          'DEMO PREVIEW',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  eval.headline,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  eval.detail,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
