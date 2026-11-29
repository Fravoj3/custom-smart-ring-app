import 'package:material_ui/material_ui.dart';

import '../../ble/r11m_protocol.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../today_screen.dart';

/// Slim desktop top bar (`>= 768px`) showing page title on the left and
/// compact ring / battery / sync / peer status pills on the right.
class DesktopStatusBar extends StatelessWidget {
  const DesktopStatusBar({
    super.key,
    required this.title,
    required this.state,
    this.showBack = false,
  });

  final String title;
  final AppState state;
  final bool showBack;

  String _fmtShortTime(DateTime? dt) {
    if (dt == null) return '--:--';
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final batPct = state.currentBatteryPct;
    final batState = state.currentBatteryState;
    final batEst = state.batteryEstimate;

    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Row(
        children: [
          if (showBack) ...[
            IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back, size: 18),
              style: IconButton.styleFrom(
                backgroundColor: AppColors.card,
                side: const BorderSide(color: AppColors.hairline),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Text(
            title.toUpperCase(),
            style: AppText.monoLabel(
              color: AppColors.textPrimary,
              size: 13,
              spacing: 1.8,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
              // Ring online/offline pill
              _StatusPill(
                onTap: state.isConnected
                    ? state.disconnectRing
                    : () => showRingPickerDialog(context, state),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: state.isConnected
                            ? AppColors.textPrimary
                            : AppColors.nothingRed,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Text(
                      state.isConnected ? 'ONLINE' : 'OFFLINE',
                      style: AppText.monoLabel(
                        color: AppColors.textPrimary,
                        size: 10,
                        spacing: 0.9,
                      ),
                    ),
                  ],
                ),
              ),
              if (batPct != null)
                _StatusPill(
                  onTap: () => showBatteryHistoryDialog(context, state),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        batState == R11mBatteryState.charging
                            ? Icons.battery_charging_full
                            : Icons.battery_std,
                        size: 14,
                        color: batPct <= 20
                            ? AppColors.nothingRed
                            : AppColors.textPrimary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '$batPct% · ${batEst.formattedRemaining}',
                        style: AppText.monoLabel(
                          color: AppColors.textPrimary,
                          size: 10,
                          spacing: 0.6,
                        ),
                      ),
                    ],
                  ),
                ),
              if (state.settings.hasPairedPeer)
                _StatusPill(
                  onTap: state.isLanSyncing ? null : () => state.syncWithLanPeer(),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: state.pairedPeerOnline == true
                              ? AppColors.textPrimary
                              : AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${(state.settings.pairedPeerName ?? 'PEER').toUpperCase()} ${_fmtShortTime(state.lastLanSyncAt)}',
                        style: AppText.monoLabel(
                          color: AppColors.textSecondary,
                          size: 10,
                          spacing: 0.6,
                        ),
                      ),
                    ],
                  ),
                ),
              _StatusPill(
                onTap: (state.isSyncing || state.isAutoConnecting)
                    ? null
                    : () {
                        if (state.isConnected) {
                          state.syncRingNow();
                        } else if (state.settings.savedDeviceId != null) {
                          state.attemptAutoConnect();
                        } else {
                          showRingPickerDialog(context, state);
                        }
                      },
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (state.isSyncing || state.isAutoConnecting)
                      const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: AppColors.nothingRed,
                        ),
                      )
                    else
                      const Icon(
                        Icons.sync,
                        size: 14,
                        color: AppColors.textPrimary,
                      ),
                    const SizedBox(width: 6),
                    Text(
                      state.lastSyncAt != null
                          ? 'SYNC ${_fmtShortTime(state.lastSyncAt)}'
                          : 'SYNC',
                      style: AppText.monoLabel(
                        color: AppColors.textPrimary,
                        size: 10,
                        spacing: 0.8,
                      ),
                    ),
                  ],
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

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: const BorderSide(color: AppColors.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        hoverColor: Colors.white.withValues(alpha: 0.05),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: child,
        ),
      ),
    );
  }
}
