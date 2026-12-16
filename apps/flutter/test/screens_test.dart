import 'dart:convert';
import 'dart:typed_data';

import 'package:dingtou_diary/device_services.dart';
import 'package:dingtou_diary/diary.dart';
import 'package:dingtou_diary/screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Device implements DeviceServices {
  String zone = 'Asia/Shanghai';
  Uint8List? selected, saved;
  bool acceptExport = true;
  @override
  Future<String> localZone() async => zone;
  @override
  Future<Uint8List?> pickBackup() async => selected;
  @override
  Future<bool> saveBackup(Uint8List bytes) async {
    saved = bytes;
    return acceptExport;
  }
}

void main() {
  late DiaryRepository repo;
  late _Device device;
  // The device calendar is already on Monday, while New York is still on Sunday.
  final now = DateTime.utc(2026, 12, 7, 1, 30, 45, 123);
  setUpAll(sqfliteFfiInit);
  setUp(() async {
    repo = await DiaryRepository.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfiNoIsolate,
    );
    device = _Device();
  });
  tearDown(() => repo.close());
  Future<void> start(WidgetTester t, {Size? size, double scale = 1}) async {
    if (size != null) {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
    }
    await t.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: DiaryHome(repository: repo, services: device, now: () => now),
      ),
    );
    await t.pumpAndSettle();
  }

  Finder key(String name) => find.byKey(ValueKey(name));
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> nav(WidgetTester t, String label) => tap(
    t,
    find
        .descendant(of: find.byType(NavigationBar), matching: find.text(label))
        .first,
  );

  for (final width in [320.0, 375.0]) {
    testWidgets(
      'quick add and save remain reachable at width $width with a keyboard',
      (t) async {
        await start(t, size: Size(width, 640), scale: 1.35);
        for (final c in ['读书', '健身', '投资', '帮朋友', '陪家人']) {
          expect(find.text(c), findsOneWidget);
        }
        await tap(t, key('add-reading'));
        await tap(t, key('save-entry'));
        expect((await repo.list()).single.note, '');
        expect((await repo.list()).single.occurredAt, now);
        await tap(t, key('add-exercise'));
        await t.enterText(key('entry-note'), '绕操场跑步');
        t.view.viewInsets = const FakeViewPadding(bottom: 260);
        addTearDown(t.view.resetViewInsets);
        await t.pumpAndSettle();
        expect(t.getBottomRight(key('save-entry')).dy, lessThanOrEqualTo(380));
        await t.tap(key('save-entry'));
        await t.pumpAndSettle();
        final entries = await repo.list();
        expect(entries, hasLength(2));
        expect(
          entries.singleWhere((e) => e.category == Category.exercise).note,
          '绕操场跑步',
        );
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'timeline and week use event-local dates, filters open originals; delete needs confirmation',
    (t) async {
      final eastern = await repo.create(
        category: Category.family,
        occurredAt: now,
        timeZoneID: 'Asia/Shanghai',
        note: '一起吃早餐',
      );
      await repo.create(
        category: Category.reading,
        occurredAt: now,
        timeZoneID: 'America/New_York',
        note: '周日的原文',
      );
      await start(t);
      await nav(t, '时间线');
      expect(
        t.getTopLeft(find.text('2026-12-07')).dy,
        lessThan(t.getTopLeft(find.text('2026-12-06')).dy),
      );
      await tap(t, key('filter-reading'));
      expect(find.text('周日的原文'), findsOneWidget);
      expect(find.text('一起吃早餐'), findsNothing);
      await nav(t, '本周');
      expect(find.text('读书 0 条'), findsOneWidget);
      expect(find.text('陪家人 1 条'), findsOneWidget);
      await tap(t, key('filter-family'));
      await tap(t, key('entry-${eastern.id}'));
      await tap(t, find.byTooltip('删除记录'));
      await tap(t, find.text('取消'));
      expect(await repo.list(), hasLength(2));
      await tap(t, find.byTooltip('删除记录'));
      await tap(t, find.text('确认删除'));
      expect(find.text('陪家人 0 条'), findsOneWidget);
      expect(find.text('本周还没有陪家人记录。'), findsOneWidget);
      expect((await repo.list()).single.note, '周日的原文');
    },
  );

  testWidgets(
    'editing after travel preserves exact instant; backfill reinterprets picked date in event zone',
    (t) async {
      device.zone = 'UTC';
      final e = await repo.create(
        category: Category.reading,
        occurredAt: now,
        timeZoneID: 'America/New_York',
        note: '原话',
        durationMinutes: 20,
      );
      await start(t);
      await tap(t, key('entry-${e.id}'));
      expect(find.text('2026-12-06'), findsOneWidget);
      expect(find.text('20:30'), findsOneWidget);
      await t.enterText(key('entry-note'), '修改后\n保留原文');
      await tap(t, key('save-entry'));
      final edited = (await repo.list()).single;
      expect(edited.occurredAt, now);
      expect(edited.timeZoneID, e.timeZoneID);
      expect(edited.durationMinutes, 20);
      await tap(t, key('entry-${e.id}'));
      await tap(t, key('event-date'));
      await tap(t, find.text('5').first);
      await tap(t, find.text('确定'));
      await tap(t, key('event-zone'));
      await t.enterText(find.byType(TextField), 'Asia/Shanghai');
      await t.pumpAndSettle();
      await tap(t, find.widgetWithText(ListTile, 'Asia/Shanghai'));
      await tap(t, key('save-entry'));
      final moved = (await repo.list()).single;
      expect(moved.timeZoneID, 'Asia/Shanghai');
      expect(moved.occurredAt, DateTime.utc(2026, 12, 5, 12, 30));
      expect(moved.note, '修改后\n保留原文');
    },
  );

  testWidgets('invalid duration stays on form without writing', (t) async {
    await start(t);
    await tap(t, key('add-exercise'));
    await t.enterText(key('entry-minutes'), '0');
    await tap(t, key('save-entry'));
    expect(find.textContaining('之间的整数'), findsOneWidget);
    expect(await repo.list(), isEmpty);
    await t.enterText(key('entry-minutes'), '15');
    await tap(t, key('save-entry'));
    expect((await repo.list()).single.durationMinutes, 15);
  });

  testWidgets(
    'backup warns before writing and reports cancellation, duplicate, conflict, invalid and success',
    (t) async {
      final e = await repo.create(
        category: Category.friends,
        occurredAt: now,
        timeZoneID: 'UTC',
        note: '给朋友寄书',
      );
      await start(t);
      await tap(t, find.byTooltip('备份与迁移'));
      await tap(t, find.text('导出备份'));
      expect(find.textContaining('备份文件没有加密'), findsOneWidget);
      expect(device.saved, isNull);
      await tap(t, find.text('取消'));
      expect(device.saved, isNull);
      expect(find.text('已取消导出。'), findsOneWidget);
      await tap(t, find.text('导出备份'));
      await tap(t, find.text('继续导出'));
      expect(BackupCodec.decode(utf8.decode(device.saved!)), [e]);
      expect(find.text('备份已导出。'), findsOneWidget);
      await tap(t, find.text('导入备份'));
      expect(find.text('已取消导入。'), findsOneWidget);
      device.selected = device.saved;
      await tap(t, find.text('导入备份'));
      expect(find.textContaining('新增 0 条，跳过 1 条'), findsOneWidget);
      Uint8List bytes(Object obj) =>
          Uint8List.fromList(utf8.encode(jsonEncode(obj)));
      final second = {
        ...e.toJson(),
        'id': 'ffffffff-ffff-4fff-9fff-ffffffffffff',
      };
      device.selected = bytes({
        'schemaVersion': 1,
        'entries': [
          second,
          {...e.toJson(), 'note': '另一版本'},
        ],
      });
      await tap(t, find.text('导入备份'));
      expect(find.textContaining('内容冲突。原有记录未更改'), findsOneWidget);
      expect(await repo.list(), [e]);
      device.selected = Uint8List.fromList([0xff]);
      await tap(t, find.text('导入备份'));
      expect(find.textContaining('文件格式或记录内容无效'), findsOneWidget);
      device.selected = bytes({
        'schemaVersion': 1,
        'entries': [second],
      });
      await tap(t, find.text('导入备份'));
      expect(find.textContaining('新增 1 条，跳过 0 条'), findsOneWidget);
      expect(await repo.list(), hasLength(2));
    },
  );
}
