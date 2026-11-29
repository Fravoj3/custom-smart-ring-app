import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/app_settings.dart';
import '../data/lan_sync.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.state});

  final AppState state;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _syncFolderCtrl;
  late final TextEditingController _peerHostCtrl;
  late final TextEditingController _peerPinCtrl;
  bool _showOwnAddressAndCode = false;
  bool _showEnterPeerForm = false;

  @override
  void initState() {
    super.initState();
    _syncFolderCtrl = TextEditingController(text: widget.state.syncthingFolder);
    _peerHostCtrl = TextEditingController(
      text: widget.state.settings.pairedPeerUrl ?? '',
    );
    _peerPinCtrl = TextEditingController();
  }

  @override
  void didUpdateWidget(covariant SettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_syncFolderCtrl.text != widget.state.syncthingFolder &&
        !FocusScope.of(context).hasFocus) {
      _syncFolderCtrl.text = widget.state.syncthingFolder;
    }
  }

  @override
  void dispose() {
    _syncFolderCtrl.dispose();
    _peerHostCtrl.dispose();
    _peerPinCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final s = state.settings;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 780;
        final displayCard = _buildDisplayAndGoalsCard(state, s);
        final deviceCard = _buildDeviceAndSyncCard(state, s);
        final lanCard = _buildLanPeerSyncCard(state, s);
        final calibrationCard = _buildCalibrationCard(state, s);
        final syncthingCard = _buildSyncthingAndDataCard(state);

        if (wide) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: displayCard),
                  const SizedBox(width: 14),
                  Expanded(child: deviceCard),
                ],
              ),
              const SizedBox(height: 14),
              lanCard,
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: calibrationCard),
                  const SizedBox(width: 14),
                  Expanded(child: syncthingCard),
                ],
              ),
            ],
          );
        }

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            displayCard,
            const SizedBox(height: 12),
            deviceCard,
            const SizedBox(height: 12),
            lanCard,
            const SizedBox(height: 12),
            calibrationCard,
            const SizedBox(height: 12),
            syncthingCard,
          ],
        );
      },
    );
  }

  Widget _buildDisplayAndGoalsCard(AppState state, AppSettings s) {
    return HairlineCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Display Mode & Daily Rings',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Switch between Computer (wide rail) and Phone (compact bar) layouts.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
          const SizedBox(height: 12),
          SegmentedButton<DisplayModePref>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: DisplayModePref.auto,
                label: Text('Auto'),
              ),
              ButtonSegment(
                value: DisplayModePref.desktop,
                label: Text('Computer'),
              ),
              ButtonSegment(
                value: DisplayModePref.phone,
                label: Text('Phone'),
              ),
            ],
            selected: {s.displayMode},
            onSelectionChanged: (selection) {
              state.updateSettings(s.copyWith(displayMode: selection.first));
            },
          ),
          const SizedBox(height: 16),
          _SliderRow(
            label: 'Move Ring Goal',
            valueLabel: '${s.caloriesGoal} kcal',
            value: s.caloriesGoal.toDouble(),
            min: 200,
            max: 1000,
            divisions: 16,
            color: AppColors.coral,
            onChanged: (v) =>
                state.updateSettings(s.copyWith(caloriesGoal: v.round())),
          ),
          _SliderRow(
            label: 'Steps Ring Goal',
            valueLabel: '${s.stepGoal} steps',
            value: s.stepGoal.toDouble(),
            min: 4000,
            max: 18000,
            divisions: 14,
            color: AppColors.teal,
            onChanged: (v) =>
                state.updateSettings(s.copyWith(stepGoal: v.round())),
          ),
          _SliderRow(
            label: 'Sleep Ring Goal',
            valueLabel: '${s.sleepGoalHours.toStringAsFixed(1)} h',
            value: s.sleepGoalHours,
            min: 5.5,
            max: 10.0,
            divisions: 9,
            color: AppColors.deepBlue,
            onChanged: (v) =>
                state.updateSettings(s.copyWith(sleepGoalHours: v)),
          ),
        ],
      ),
    );
  }

  Widget _buildDeviceAndSyncCard(AppState state, AppSettings s) {
    final savedText = s.savedDeviceId != null
        ? '${s.savedDeviceName ?? 'R11M'} (${s.savedDeviceId})'
        : 'No ring remembered yet (connect once on Today)';

    return HairlineCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Ring Connection & Sync',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            savedText,
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
          const SizedBox(height: 10),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Auto-connect remembered ring',
              style: TextStyle(fontSize: 13),
            ),
            subtitle: const Text(
              'Automatically reconnect on launch without pairing dialogs',
              style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
            ),
            value: s.autoConnect,
            activeThumbColor: AppColors.teal,
            onChanged: (v) => state.updateSettings(s.copyWith(autoConnect: v)),
          ),
          const SizedBox(height: 6),
          const Text(
            'How often ring measures (HR & SpO2)',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          const Text(
            'Sets how often the ring records automatic vitals on its own',
            style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              for (final mins in const [15, 30, 60])
                ChoiceChip(
                  label: Text('${mins}m'),
                  selected: state.autoMonitorMinutes == mins,
                  onSelected: (_) => state.updateAutoMonitorInterval(mins),
                ),
            ],
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Auto-sync with ring',
              style: TextStyle(fontSize: 13),
            ),
            subtitle: Text(
              s.backgroundSyncEnabled
                  ? 'Pulls ring history every ${s.backgroundSyncMinutes} min while connected'
                  : 'Manual ring sync only',
              style:
                  const TextStyle(fontSize: 11, color: AppColors.textSecondary),
            ),
            value: s.backgroundSyncEnabled,
            activeThumbColor: AppColors.teal,
            onChanged: (v) =>
                state.updateSettings(s.copyWith(backgroundSyncEnabled: v)),
          ),
          if (s.backgroundSyncEnabled) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                for (final mins in [15, 30, 60, 120])
                  ChoiceChip(
                    label: Text('${mins}m'),
                    selected: s.backgroundSyncMinutes == mins,
                    onSelected: (_) => state.updateSettings(
                      s.copyWith(backgroundSyncMinutes: mins),
                    ),
                  ),
              ],
            ),
          ],
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Background sync when app is closed',
              style: TextStyle(fontSize: 13),
            ),
            subtitle: const Text(
              'Keep syncing ring & peers periodically even when the app is closed',
              style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
            ),
            value: s.closedAppBackgroundSync,
            activeThumbColor: AppColors.nothingRed,
            onChanged: (v) =>
                state.updateSettings(s.copyWith(closedAppBackgroundSync: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Live step sync (foreground only)',
              style: TextStyle(fontSize: 13),
            ),
            subtitle: Text(
              state.isLiveStepBatteryBlocked
                  ? 'Paused right now because ring battery is ≤ ${s.liveStepMinBatteryPct}%'
                  : 'Streams live steps & 30s updates while app is open (stops in background)',
              style: TextStyle(
                fontSize: 11,
                color: state.isLiveStepBatteryBlocked
                    ? AppColors.amber
                    : AppColors.textSecondary,
              ),
            ),
            value: s.foregroundStepSync,
            activeThumbColor: AppColors.teal,
            onChanged: (v) =>
                state.updateSettings(s.copyWith(foregroundStepSync: v)),
          ),
          if (s.foregroundStepSync)
            _SliderRow(
              label: 'Pause live steps below battery',
              valueLabel: s.liveStepMinBatteryPct == 0
                  ? 'Off'
                  : '${s.liveStepMinBatteryPct}%',
              value: s.liveStepMinBatteryPct.toDouble(),
              min: 0,
              max: 50,
              divisions: 10,
              color: AppColors.amber,
              onChanged: (v) => state.updateSettings(
                s.copyWith(liveStepMinBatteryPct: v.round()),
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (s.savedDeviceId != null && !state.isConnected)
                OutlinedButton.icon(
                  onPressed:
                      state.isAutoConnecting ? null : state.attemptAutoConnect,
                  icon: const Icon(Icons.bluetooth_searching, size: 16),
                  label: const Text('Reconnect Now'),
                ),
              if (s.savedDeviceId != null)
                TextButton.icon(
                  onPressed: state.forgetSavedRing,
                  style: TextButton.styleFrom(foregroundColor: AppColors.coral),
                  icon: const Icon(Icons.delete_outline, size: 16),
                  label: const Text('Forget Ring'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLanPeerSyncCard(AppState state, AppSettings s) {
    final primaryAddr = state.localIps.isNotEmpty
        ? '${state.localIps.first}:${state.lanPort}'
        : 'Not connected to Wi-Fi';
    final allAddrs = state.localIps.isEmpty
        ? 'No LAN IPv4 address found'
        : state.localIps.map((ip) => '$ip:${state.lanPort}').join('  •  ');
    final pin = s.lanPairPin ?? '------';

    return HairlineCard(
      borderColor: s.hasPairedPeer
          ? AppColors.teal.withValues(alpha: 0.35)
          : AppColors.hairline,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.wifi_tethering, color: AppColors.teal, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Connecting with Peers',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                state.lanRunning ? 'Listening' : 'Off',
                style: TextStyle(
                  color: state.lanRunning
                      ? AppColors.teal
                      : AppColors.textMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Scan Wi-Fi to pair devices without typing an IP. After pairing, IP changes are detected automatically.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Enable peer sync server',
              style: TextStyle(fontSize: 13),
            ),
            value: s.lanSyncEnabled,
            activeThumbColor: AppColors.teal,
            onChanged: (v) =>
                state.updateSettings(s.copyWith(lanSyncEnabled: v)),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed:
                    state.isDiscoveringLan ? null : state.discoverLanPeers,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.teal,
                  foregroundColor: AppColors.canvas,
                ),
                icon: const Icon(Icons.radar, size: 17),
                label: Text(
                  state.isDiscoveringLan
                      ? 'Scanning Wi-Fi...'
                      : 'Scan Wi-Fi for Devices',
                ),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  final combined = await state.prepareLanAddressAndCode();
                  await Clipboard.setData(ClipboardData(text: combined));
                  if (!mounted) return;
                  setState(() {
                    _showOwnAddressAndCode = !_showOwnAddressAndCode;
                  });
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Pairing Code displayed and copied'),
                      duration: Duration(seconds: 2),
                    ),
                  );
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  side: const BorderSide(color: AppColors.hairlineStrong),
                ),
                icon: const Icon(Icons.qr_code_2, size: 17),
                label: const Text('Show Pairing Code'),
              ),
              TextButton.icon(
                onPressed: () {
                  setState(() {
                    _showEnterPeerForm = !_showEnterPeerForm;
                  });
                },
                icon: const Icon(Icons.edit_note, size: 17),
                label: const Text('Enter IP Manually'),
              ),
            ],
          ),
          if (state.discoveredLanPeers.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final peer in state.discoveredLanPeers)
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppColors.cardElevated,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.hairlineStrong),
                ),
                child: Row(
                  children: [
                    Icon(
                      peer.platform == 'android'
                          ? Icons.phone_android
                          : Icons.computer,
                      size: 18,
                      color: AppColors.teal,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            peer.name,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            peer.platform.toUpperCase(),
                            style: AppText.monoLabel(
                              color: AppColors.textSecondary,
                              size: 9,
                            ),
                          ),
                        ],
                      ),
                    ),
                    FilledButton(
                      onPressed: () =>
                          _promptPinForDiscoveredPeer(context, state, peer),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.teal,
                        foregroundColor: AppColors.canvas,
                      ),
                      child: const Text('Connect'),
                    ),
                  ],
                ),
              ),
          ],
          if (_showOwnAddressAndCode) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.cardElevated,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppColors.teal.withValues(alpha: 0.4),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Enter these on the other device:',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  SelectableText(
                    'Address: $primaryAddr',
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (state.localIps.length > 1)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: SelectableText(
                        'All interfaces: $allAddrs',
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: SelectableText(
                          'Code: $pin',
                          style: const TextStyle(
                            color: AppColors.teal,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 2.0,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: state.regenerateLanPin,
                        child: const Text('New Code'),
                      ),
                    ],
                  ),
                  if (!kIsWeb && Platform.isLinux)
                    const Text(
                      'Fedora firewall: run "sudo firewall-cmd --add-port=48231/tcp" or initiate pairing from PC → Phone instead.',
                      style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 11,
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (_showEnterPeerForm) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.cardElevated,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.hairlineStrong),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Connect using Address & Code from the other device:',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: _peerHostCtrl,
                          onChanged: (val) {
                            if (val.contains('|')) {
                              final parts = val.split('|');
                              _peerHostCtrl.text = parts[0].trim();
                              if (parts.length > 1) {
                                _peerPinCtrl.text = parts[1].trim();
                              }
                            }
                          },
                          decoration: const InputDecoration(
                            labelText: 'Address (IP:Port)',
                            hintText: '192.168.1.42:48231',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: _peerPinCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: '6-digit Code',
                            hintText: '123456',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: () {
                      if (_peerHostCtrl.text.trim().isEmpty ||
                          _peerPinCtrl.text.trim().isEmpty) {
                        return;
                      }
                      state.pairWithLanPeer(
                        _peerHostCtrl.text,
                        _peerPinCtrl.text,
                      );
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.teal,
                      foregroundColor: AppColors.canvas,
                    ),
                    icon: const Icon(Icons.link, size: 16),
                    label: const Text('Connect & Sync'),
                  ),
                ],
              ),
            ),
          ],
          if (state.lanStatus != null) ...[
            const SizedBox(height: 10),
            Text(
              state.lanStatus!,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
              ),
            ),
          ],
          if (s.hasPairedPeer) ...[
            const SizedBox(height: 10),
            Text(
              'Connected peer: ${s.pairedPeerName ?? 'Device'} (${s.pairedPeerUrl})',
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed:
                      state.isLanSyncing ? null : () => state.syncWithLanPeer(),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.teal,
                    foregroundColor: AppColors.canvas,
                  ),
                  icon: const Icon(Icons.sync, size: 16),
                  label: Text(
                    state.isLanSyncing ? 'Syncing...' : 'Sync Peer Now',
                  ),
                ),
                TextButton.icon(
                  onPressed: state.unpairLanPeer,
                  style: TextButton.styleFrom(foregroundColor: AppColors.coral),
                  icon: const Icon(Icons.link_off, size: 16),
                  label: const Text('Unpair'),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: s.lanAutoSyncEnabled,
            activeTrackColor: AppColors.nothingRed,
            title: const Text(
              'Auto-sync with peer',
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: Text(
              s.lanAutoSyncEnabled
                  ? 'Syncs every ${s.lanAutoSyncMinutes} min over Wi-Fi (including background)'
                  : 'Manual peer sync only',
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
              ),
            ),
            onChanged: (v) =>
                state.updateSettings(s.copyWith(lanAutoSyncEnabled: v)),
          ),
          if (s.lanAutoSyncEnabled) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final mins in const [5, 15, 30, 60])
                  ChoiceChip(
                    label: Text('${mins}m'),
                    selected: s.lanAutoSyncMinutes == mins,
                    onSelected: (_) => state.updateSettings(
                      s.copyWith(lanAutoSyncMinutes: mins),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _promptPinForDiscoveredPeer(
    BuildContext context,
    AppState state,
    DiscoveredLanPeer peer,
  ) async {
    final ctrl = TextEditingController();
    final pin = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.card,
        title: Text('Pair with ${peer.name}'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '6-digit Pairing Code',
            hintText: '123456',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Connect'),
          ),
        ],
      ),
    );
    if (pin != null && pin.isNotEmpty) {
      await state.pairWithLanPeer(peer.url, pin);
    }
  }

  Widget _buildCalibrationCard(AppState state, AppSettings s) {
    final summary =
        'HR ${s.hrOffsetBpm >= 0 ? '+' : ''}${s.hrOffsetBpm} bpm · '
        'SpO2 ${s.spo2OffsetPct >= 0 ? '+' : ''}${s.spo2OffsetPct}% · '
        'Stride ${s.strideCm} cm';
    return HairlineCard(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => CalibrationScreen(state: state),
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.tune, color: AppColors.teal, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Calibration',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  summary,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: AppColors.textSecondary),
        ],
      ),
    );
  }

  Widget _buildSyncthingAndDataCard(AppState state) {
    return HairlineCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Syncthing & Preview Data',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _syncFolderCtrl,
            decoration: const InputDecoration(
              labelText: 'Syncthing Shared Folder (.jsonl)',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: () => state.setSyncthingFolder(_syncFolderCtrl.text),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.teal,
                  foregroundColor: AppColors.canvas,
                ),
                child: const Text('Save & Import'),
              ),
              OutlinedButton.icon(
                onPressed: state.refreshSyncthing,
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Check New Files'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Demo / Mock Data Preview',
              style: TextStyle(fontSize: 13),
            ),
            subtitle: const Text(
              '30-day synthetic dataset for charts, rings & hypnogram preview',
              style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
            ),
            value: state.demoMode,
            activeThumbColor: AppColors.teal,
            onChanged: state.setDemoMode,
          ),
        ],
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.color,
    required this.onChanged,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final Color color;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                ),
              ),
            ),
            Text(
              valueLabel,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          activeColor: color,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class CalibrationScreen extends StatelessWidget {
  const CalibrationScreen({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        final s = state.settings;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Calibration'),
            actions: [
              TextButton(
                onPressed: () => state.updateSettings(
                  s.copyWith(
                    hrOffsetBpm: 0,
                    spo2OffsetPct: 0,
                    sbpOffset: 0,
                    dbpOffset: 0,
                    strainZThreshold: 1.5,
                    strideCm: 74,
                    weightKg: 70,
                  ),
                ),
                child: const Text('Reset'),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              HairlineCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Sensor & Baseline Calibration',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Tune offsets against a reference cuff, pulse oximeter, or chest strap. Changes sync across paired peers.',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _SliderRow(
                      label: 'Heart Rate Offset',
                      valueLabel:
                          '${s.hrOffsetBpm >= 0 ? '+' : ''}${s.hrOffsetBpm} bpm',
                      value: s.hrOffsetBpm.toDouble(),
                      min: -15,
                      max: 15,
                      divisions: 30,
                      color: AppColors.coral,
                      onChanged: (v) => state.updateSettings(
                        s.copyWith(hrOffsetBpm: v.round()),
                      ),
                    ),
                    _SliderRow(
                      label: 'SpO2 Offset',
                      valueLabel:
                          '${s.spo2OffsetPct >= 0 ? '+' : ''}${s.spo2OffsetPct}%',
                      value: s.spo2OffsetPct.toDouble(),
                      min: -5,
                      max: 5,
                      divisions: 10,
                      color: AppColors.teal,
                      onChanged: (v) => state.updateSettings(
                        s.copyWith(spo2OffsetPct: v.round()),
                      ),
                    ),
                    _SliderRow(
                      label: 'BP Systolic (SBP) Offset',
                      valueLabel:
                          '${s.sbpOffset >= 0 ? '+' : ''}${s.sbpOffset} mmHg',
                      value: s.sbpOffset.toDouble(),
                      min: -20,
                      max: 20,
                      divisions: 40,
                      color: AppColors.amber,
                      onChanged: (v) => state.updateSettings(
                        s.copyWith(sbpOffset: v.round()),
                      ),
                    ),
                    _SliderRow(
                      label: 'BP Diastolic (DBP) Offset',
                      valueLabel:
                          '${s.dbpOffset >= 0 ? '+' : ''}${s.dbpOffset} mmHg',
                      value: s.dbpOffset.toDouble(),
                      min: -15,
                      max: 15,
                      divisions: 30,
                      color: AppColors.deepBlue,
                      onChanged: (v) => state.updateSettings(
                        s.copyWith(dbpOffset: v.round()),
                      ),
                    ),
                    _SliderRow(
                      label: 'Stride Length',
                      valueLabel: '${s.strideCm} cm',
                      value: s.strideCm.toDouble(),
                      min: 50,
                      max: 105,
                      divisions: 55,
                      color: AppColors.teal,
                      onChanged: (v) => state.updateSettings(
                        s.copyWith(strideCm: v.round()),
                      ),
                    ),
                    _SliderRow(
                      label: 'Body Weight (speed-adjusted kcal)',
                      valueLabel: '${s.weightKg} kg',
                      value: s.weightKg.toDouble(),
                      min: 35,
                      max: 180,
                      divisions: 145,
                      color: AppColors.amber,
                      onChanged: (v) => state.updateSettings(
                        s.copyWith(weightKg: v.round()),
                      ),
                    ),
                    _SliderRow(
                      label: 'Illness / Strain Watch Sensitivity',
                      valueLabel: 'z > ${s.strainZThreshold.toStringAsFixed(1)}',
                      value: s.strainZThreshold,
                      min: 1.2,
                      max: 2.5,
                      divisions: 13,
                      color: AppColors.coral,
                      onChanged: (v) => state.updateSettings(
                        s.copyWith(strainZThreshold: v),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
