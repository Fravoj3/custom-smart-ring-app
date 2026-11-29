import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:r11m_health/ble/r11m_protocol.dart';
import 'package:r11m_health/data/app_settings.dart';
import 'package:r11m_health/data/local_db.dart';
import 'package:r11m_health/main.dart';
import 'package:r11m_health/state/app_state.dart';

class _InMemoryHealthStore implements HealthStore {
  final Map<String, String> _prefs = {};
  final Map<String, Set<String>> _tags = {};

  @override
  Future<void> close() async {}

  @override
  Future<Map<String, Set<String>>> getActiveTagsByDay() async => {
        for (final e in _tags.entries) e.key: Set<String>.from(e.value),
      };

  @override
  Future<List<DailyTagRecord>> getAllTagRecords() async => const [];

  @override
  Future<List<R11mHrRecord>> getHrSamplesInRange(int startS, int endS) async =>
      const [];

  @override
  Future<String?> getPref(String key) async => _prefs[key];

  @override
  Future<List<R11mSleepSession>> getSleepSessions({int limit = 60}) async =>
      const [];

  @override
  Future<List<Spo2Sample>> getSpo2SamplesInRange(int startS, int endS) async =>
      const [];

  @override
  Future<List<R11mSportRecord>> getSportIntervalsInRange(
    int startS,
    int endS,
  ) async =>
      const [];

  @override
  Future<List<BatterySample>> getBatterySamples({int limit = 500}) async =>
      const [];

  @override
  Future<List<SyncLogRecord>> getSyncLogs({int limit = 200}) async => const [];

  @override
  Future<SyncInsertStats> insertSyncBundle({
    List<R11mHrRecord> hrSamples = const [],
    List<Spo2Sample> spo2Samples = const [],
    List<R11mSportRecord> sportIntervals = const [],
    List<R11mSleepSession> sleepSessions = const [],
    List<DailyTagRecord> dailyTags = const [],
    List<BatterySample> batterySamples = const [],
    List<SyncLogRecord> syncLogs = const [],
  }) async =>
      const SyncInsertStats();

  @override
  Future<bool> isFileImported(String filename) async => false;

  @override
  Future<void> markFileImported(
    String filename,
    int recordCount, {
    int? importedAtS,
  }) async {}

  @override
  Future<void> setDailyTag({
    required String dayKey,
    required String tag,
    required bool active,
    int? updatedAtS,
  }) async {
    final set = _tags.putIfAbsent(dayKey, () => <String>{});
    if (active) {
      set.add(tag);
    } else {
      set.remove(tag);
    }
  }

  @override
  Future<void> setPref(String key, String value) async {
    _prefs[key] = value;
  }
}

void main() {
  testWidgets(
    'R11M Health renders rings, 5 tabs, Activity drill-down, Computer/Phone modes, and Demo toggle',
    (WidgetTester tester) async {
      final store = _InMemoryHealthStore();
      final state = AppState(db: store);
      await state.init(
        enableSyncthingOnLaunch: false,
        enableAutoConnect: false,
        enableBackgroundSyncTimer: false,
        enableLanSync: false,
        initialSyncFolder: '/tmp/RingSyncTest',
      );

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(R11mHealthApp(state: state));
      await tester.pumpAndSettle();

      // Phone viewport (412x915) -> Phone mode with 3-tab NavigationBar & dot-matrix rings.
      expect(find.text('DAILY RINGS'), findsOneWidget);
      expect(find.text('DEMO'), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);

      // Tap Activity card from Today to open Activity & Pace detail screen.
      await tester.scrollUntilVisible(
        find.text('ACTIVITY'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('ACTIVITY'));
      await tester.pumpAndSettle();
      expect(find.text('Activity & Pace'), findsOneWidget);
      expect(find.text('Activity & Walking Speed'), findsOneWidget);
      await tester.tap(find.text('Week'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Month'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Tap Sleep card from Today to open Sleep detail screen.
      await tester.scrollUntilVisible(
        find.text('SLEEP'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('SLEEP'));
      await tester.pumpAndSettle();
      expect(find.text('Hypnogram & Overnight HR'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Tap Heart card from Today to open Heart & Vitals detail screen.
      await tester.scrollUntilVisible(
        find.text('HEART'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('HEART'));
      await tester.pumpAndSettle();
      expect(find.text('24h Heart Rate'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Blood Pressure & SpO2 History'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Blood Pressure & SpO2 History'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Navigate to Trends tab (verdict + 28-day charts live here now).
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Trends'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('28-Day Nocturnal Resting HR'), findsOneWidget);

      // Navigate to Settings tab and switch to Computer display mode.
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Settings'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Display Mode & Daily Rings'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Ring Connection & Sync'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Ring Connection & Sync'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Connecting with Peers'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Connecting with Peers'), findsOneWidget);
      expect(find.text('Scan Wi-Fi for Devices'), findsOneWidget);
      expect(find.text('Show Pairing Code'), findsOneWidget);
      expect(find.text('Enter IP Manually'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Calibration'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Calibration'), findsOneWidget);

      tester.view.physicalSize = const Size(1280, 800);
      await state.updateSettings(
        state.settings.copyWith(displayMode: DisplayModePref.desktop),
      );
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.text('TODAY'), findsOneWidget);
      expect(find.text('TRENDS'), findsOneWidget);
      expect(find.text('SETTINGS'), findsOneWidget);

      // Switch back to Today & toggle Demo mode off.
      await tester.tap(find.text('TODAY'));
      await tester.pumpAndSettle();
      await state.setDemoMode(false);
      await tester.pumpAndSettle();
      await tester.tap(find.text('TRENDS'));
      await tester.pumpAndSettle();
      expect(find.text('Learning baseline (Day 0/14)'), findsOneWidget);

      state.dispose();
    },
  );
}
