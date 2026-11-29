import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'data/app_settings.dart';
import 'data/local_db.dart';
import 'state/app_state.dart';
import 'theme/app_theme.dart';
import 'ui/heart_screen.dart';
import 'ui/settings_screen.dart';
import 'ui/sleep_screen.dart';
import 'ui/today_screen.dart';
import 'ui/trends_screen.dart';
import 'ui/widgets/desktop_status_bar.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = await LocalDb.open();
  final state = AppState(db: db);
  if (args.contains('--lan-server')) {
    await state.init(
      enableLanSync: true,
      enableBackgroundSyncTimer: false,
      enableAutoConnect: false,
    );
    final done = Completer<void>();
    ProcessSignal.sigterm.watch().listen((_) {
      if (!done.isCompleted) done.complete();
    });
    ProcessSignal.sigint.watch().listen((_) {
      if (!done.isCompleted) done.complete();
    });
    await done.future;
    state.dispose();
    exit(0);
  }
  if (args.contains('--background-sync')) {
    await state.init(
      enableLanSync: false,
      enableBackgroundSyncTimer: false,
      enableAutoConnect: false,
    );
    await state.runOneShotBackgroundSync();
    await state.disposeWithoutClosingDb();
    exit(0);
  }
  await state.init();
  runApp(R11mHealthApp(state: state));
}

@pragma('vm:entry-point')
Future<void> backgroundSyncMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final db = await LocalDb.open();
    final state = AppState(db: db);
    await state.init(
      enableLanSync: false,
      enableBackgroundSyncTimer: false,
      enableAutoConnect: false,
    );
    await state.runOneShotBackgroundSync();
    await state.disposeWithoutClosingDb();
  } catch (_) {}
  try {
    const channel = MethodChannel('com.example.r11m_health/background');
    await channel.invokeMethod('backgroundSyncDone');
  } catch (_) {}
}

class R11mHealthApp extends StatelessWidget {
  const R11mHealthApp({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'R11M Health',
      debugShowCheckedModeBanner: false,
      theme: buildR11mDarkTheme(),
      home: HomeShell(state: state),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.state});

  final AppState state;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    widget.state.setAppForeground(state == AppLifecycleState.resumed);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.state,
      builder: (context, _) {
        final state = widget.state;
        final mode = state.settings.displayMode;

        return LayoutBuilder(
          builder: (context, constraints) {
            final useDesktopShell = switch (mode) {
              DisplayModePref.desktop => true,
              DisplayModePref.phone => false,
              DisplayModePref.auto => constraints.maxWidth >= 768,
            };

            final clampedTab = _tabIndex.clamp(0, 2);
            final body = switch (clampedTab) {
              0 => TodayScreen(
                  state: state,
                  onOpenTrends: () => setState(() => _tabIndex = 1),
                  onOpenSleep: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => _DetailScreenScaffold(
                        title: 'Sleep',
                        state: state,
                        child: SleepScreen(state: state),
                      ),
                    ),
                  ),
                  onOpenHeart: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => _DetailScreenScaffold(
                        title: 'Heart & Vitals',
                        state: state,
                        child: HeartScreen(state: state),
                      ),
                    ),
                  ),
                ),
              1 => TrendsScreen(state: state),
              _ => SettingsScreen(state: state),
            };

            final maxContentWidth = switch (mode) {
              DisplayModePref.phone => 480.0,
              DisplayModePref.desktop => 1760.0,
              DisplayModePref.auto => useDesktopShell ? 1760.0 : 680.0,
            };

            final centeredBody = SafeArea(
              bottom: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxContentWidth),
                  child: body,
                ),
              ),
            );

            return Scaffold(
              body: useDesktopShell
                  ? Row(
                      children: [
                        _NothingSidebarRail(
                          selectedIndex: clampedTab,
                          expanded: constraints.maxWidth >= 1100,
                          onSelect: (idx) => setState(() => _tabIndex = idx),
                        ),
                        Expanded(child: centeredBody),
                      ],
                    )
                  : centeredBody,
              bottomNavigationBar: useDesktopShell
                  ? null
                  : Container(
                      decoration: const BoxDecoration(
                        border: Border(
                          top: BorderSide(color: AppColors.hairline),
                        ),
                      ),
                      child: NavigationBar(
                        selectedIndex: clampedTab,
                        onDestinationSelected: (idx) =>
                            setState(() => _tabIndex = idx),
                        destinations: const [
                          NavigationDestination(
                            icon: Icon(Icons.today_outlined),
                            selectedIcon: Icon(Icons.today),
                            label: 'Today',
                          ),
                          NavigationDestination(
                            icon: Icon(Icons.show_chart),
                            selectedIcon: Icon(Icons.area_chart),
                            label: 'Trends',
                          ),
                          NavigationDestination(
                            icon: Icon(Icons.settings_outlined),
                            selectedIcon: Icon(Icons.settings),
                            label: 'Settings',
                          ),
                        ],
                      ),
                    ),
            );
          },
        );
      },
    );
  }
}

class _NothingSidebarRail extends StatelessWidget {
  const _NothingSidebarRail({
    required this.selectedIndex,
    required this.expanded,
    required this.onSelect,
  });

  final int selectedIndex;
  final bool expanded;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    const items = [
      (label: 'TODAY', icon: Icons.today_outlined, activeIcon: Icons.today),
      (label: 'TRENDS', icon: Icons.show_chart, activeIcon: Icons.area_chart),
      (
        label: 'SETTINGS',
        icon: Icons.settings_outlined,
        activeIcon: Icons.settings,
      ),
    ];

    return Container(
      width: expanded ? 210 : 76,
      decoration: const BoxDecoration(
        color: AppColors.card,
        border: Border(right: BorderSide(color: AppColors.hairline)),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
          child: Column(
            crossAxisAlignment: expanded
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: [
              Padding(
                padding: EdgeInsets.symmetric(horizontal: expanded ? 10 : 0),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: AppColors.nothingRed,
                        shape: BoxShape.circle,
                      ),
                    ),
                    if (expanded) ...[
                      const SizedBox(width: 8),
                      Text(
                        'R11M',
                        style: AppText.monoLabel(
                          color: AppColors.textPrimary,
                          size: 13,
                          spacing: 2.0,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 28),
              for (var i = 0; i < items.length; i++) ...[
                _SidebarNavButton(
                  label: items[i].label,
                  icon: selectedIndex == i ? items[i].activeIcon : items[i].icon,
                  selected: selectedIndex == i,
                  expanded: expanded,
                  onTap: () => onSelect(i),
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarNavButton extends StatelessWidget {
  const _SidebarNavButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.expanded,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.cardElevated : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(
          color: selected ? AppColors.hairlineStrong : Colors.transparent,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        hoverColor: Colors.white.withValues(alpha: 0.04),
        child: Container(
          height: 44,
          padding: EdgeInsets.symmetric(horizontal: expanded ? 14 : 0),
          alignment: expanded ? Alignment.centerLeft : Alignment.center,
          child: Row(
            mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 19,
                color: selected ? AppColors.textPrimary : AppColors.textSecondary,
              ),
              if (expanded) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: AppText.monoLabel(
                      color: selected
                          ? AppColors.textPrimary
                          : AppColors.textSecondary,
                      size: 11,
                      spacing: 1.2,
                    ),
                  ),
                ),
                if (selected)
                  Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                      color: AppColors.nothingRed,
                      shape: BoxShape.circle,
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailScreenScaffold extends StatelessWidget {
  const _DetailScreenScaffold({
    required this.title,
    required this.state,
    required this.child,
  });

  final String title;
  final AppState state;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final desktop = constraints.maxWidth >= 768;
        if (!desktop) {
          return Scaffold(
            appBar: AppBar(title: Text(title)),
            body: child,
          );
        }
        return Scaffold(
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1440),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
                      child: DesktopStatusBar(
                        title: title,
                        state: state,
                        showBack: true,
                      ),
                    ),
                    Expanded(child: child),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
