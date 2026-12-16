import 'dart:convert';
import 'dart:io';

import 'package:dingtou_diary/diary.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

String fixture(String name) =>
    File(p.join('..', '..', 'spec', 'fixtures', '$name.json'))
        .readAsStringSync();
String backup(List<Object?> entries) =>
    jsonEncode({'schemaVersion': 1, 'entries': entries});
Map<String, dynamic> firstRow() =>
    jsonDecode(fixture('valid'))['entries'][0] as Map<String, dynamic>;

void main() {
  group('backup v1', () {
    test(
      'shared valid fixture round-trips all fields, including Unicode and null',
      () {
        final text = fixture('valid');
        final entries = BackupCodec.decode(text);
        expect(entries.map((e) => e.category), [
          Category.family,
          Category.reading,
        ]);
        expect(entries.first.durationMinutes, isNull);
        expect(entries.last.note, '重读「序言」\n记下一个问题。');
        expect(jsonDecode(BackupCodec.encode(entries)), jsonDecode(text));
        expect(BackupCodec.decode(BackupCodec.encode(entries)), entries);
      },
    );

    test('reading is reserved only on entries, even when null', () {
      final root = jsonDecode(fixture('valid')) as Map<String, dynamic>;
      root['reading'] = null;
      expect(
        BackupCodec.decode(jsonEncode(root)),
        BackupCodec.decode(fixture('valid')),
      );
      for (final category in ['family', 'reading']) {
        final row = {...firstRow(), 'category': category, 'reading': null};
        expect(() => BackupCodec.decode(backup([row])), throwsFormatException);
      }
    });

    test('every entry field is mandatory', () {
      for (final key in firstRow().keys) {
        expect(
          () => BackupCodec.decode(backup([firstRow()..remove(key)])),
          throwsFormatException,
          reason: 'missing $key',
        );
      }
    });

    test('reject noncanonical values without normalizing them', () {
      final invalid = <String, List<Object?>>{
        'id': ['ABCDEF01-0000-4000-8000-000000000000', 'abc', null],
        'category': ['Reading', 'unknown', null],
        'timeZoneID': ['Mars/Base', 'utc', '+08:00', null],
        'note': [null, 7],
        'durationMinutes': [0, -1, 2147483648, 1.0, '9', false],
        'occurredAt': [
          '2025-02-29T00:00:00.000Z',
          '2024-13-01T00:00:00.000Z',
          '2024-02-29T24:00:00.000Z',
          '2024-02-29T00:00:60.000Z',
          '2024-02-29T00:00:00Z',
          '2024-02-29T00:00:00.000000Z',
          '2024-02-29T00:00:00.000+00:00',
        ],
      };
      for (final field in invalid.entries) {
        for (final badValue in field.value) {
          expect(
            () => BackupCodec.decode(
              backup([
                {...firstRow(), field.key: badValue},
              ]),
            ),
            throwsFormatException,
            reason: '${field.key}: $badValue',
          );
        }
      }
      for (final text in [
        '[]',
        '{}',
        'not JSON',
        '{"schemaVersion":1.0,"entries":[]}',
        '{"schemaVersion":1,"entries":{}}',
        backup([null]),
      ]) {
        expect(
          () => BackupCodec.decode(text),
          throwsFormatException,
          reason: text,
        );
      }
    });

    test('accept leap days, empty notes, maximum duration, extra fields and IANA aliases', () {
      final entry = BackupCodec.decode(
        backup([
          {
            ...firstRow(),
            'occurredAt': '2024-02-29T00:00:00.001Z',
            'timeZoneID': 'US/Eastern',
            'note': '',
            'durationMinutes': 2147483647,
            'future': true,
          },
        ]),
      ).single;
      expect(entry.occurredAt, DateTime.utc(2024, 2, 29, 0, 0, 0, 1));
      expect(entry.note, '');
      expect(entry.durationMinutes, 2147483647);
      expect(entry.timeZoneID, 'US/Eastern');
      expect(entry.toJson(), isNot(contains('future')));
    });
  });

  group('event calendar', () {
    test('east and west of date line use event-local days; device date selects week', () {
      final instant = DateTime.utc(2027, 1, 4, 5); // Monday UTC, Sunday in LA.
      final east = DiaryEntry.fromJson({
        ...firstRow(),
        'occurredAt': instant.toIso8601String(),
        'timeZoneID': 'Asia/Tokyo',
      });
      final west = DiaryEntry.fromJson({
        ...firstRow(),
        'id': '00000000-0000-4000-8000-000000000002',
        'occurredAt': instant.toIso8601String(),
        'timeZoneID': 'America/Los_Angeles',
      });
      expect(groupByDay([west, east]).keys, ['2027-01-04', '2027-01-03']);
      expect(thisWeek([west, east], today: DateTime(2027, 1, 3)), [west]);
      expect(thisWeek([west, east], today: DateTime(2027, 1, 4)), [east]);
    });

    test('DST fallback instants share a day and sort by instant; spring gap rejected', () {
      final first = DiaryEntry.fromJson({
        ...firstRow(),
        'occurredAt': '2026-11-01T05:30:00.000Z',
        'timeZoneID': 'America/New_York',
      });
      final second = DiaryEntry.fromJson({
        ...first.toJson(),
        'id': '00000000-0000-4000-8000-000000000002',
        'occurredAt': '2026-11-01T06:30:00.000Z',
      });
      expect(eventLocalTime(first).hour, 1);
      expect(eventLocalTime(second).hour, 1);
      expect(groupByDay([first, second]), {
        '2026-11-01': [second, first],
      });
      expect(
        eventWallTime(
          'Asia/Shanghai',
          2026,
          12,
          6,
          23,
          59,
        ).toUtc().isAtSameMomentAs(DateTime.utc(2026, 12, 6, 15, 59)),
        isTrue,
      );
      expect(
        () => eventWallTime('America/New_York', 2026, 3, 8, 2, 30),
        throwsFormatException,
      );
    });
  });

  group('file-backed SQLite', () {
    late Directory dir;
    late DiaryRepository repo;
    Future<DiaryRepository> open() => DiaryRepository.open(
      factory: databaseFactoryFfi,
      path: p.join(dir.path, 'diary.sqlite'),
    );
    setUpAll(sqfliteFfiInit);
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('dingtou-diary-');
      repo = await open();
    });
    tearDown(() async {
      await repo.close();
      await dir.delete(recursive: true);
    });

    test('all categories plus a repeated event survive restart; edit and delete persist', () async {
      final occurred = DateTime.utc(2026, 12, 7, 0, 1, 0, 123, 456);
      final saved = <DiaryEntry>[];
      for (final category in [...Category.values, Category.reading]) {
        saved.add(
          await repo.create(
            category: category,
            occurredAt: occurred,
            timeZoneID: 'UTC',
          ),
        );
      }
      expect(saved.first.occurredAt.microsecond, 0);
      await repo.close();
      repo = await open();
      expect(await repo.list(), unorderedEquals(saved));
      expect(await repo.list(category: Category.reading), hasLength(2));
      final changed = await repo.update(
        saved.first,
        category: Category.exercise,
        occurredAt: occurred,
        timeZoneID: 'Europe/Berlin',
        note: '练习',
        durationMinutes: 17,
      );
      expect(changed.createdAt, saved.first.createdAt);
      expect(changed.id, saved.first.id);
      await repo.delete(saved.last.id);
      await repo.close();
      repo = await open();
      expect(await repo.list(category: Category.reading), isEmpty);
      expect(
        await repo.list(),
        unorderedEquals([changed, ...saved.sublist(1, saved.length - 1)]),
      );
      final week = thisWeek(await repo.list(), today: DateTime(2026, 12, 13));
      expect(week.where((e) => e.category == Category.exercise), hasLength(2));
    });

    test('embedded NUL in note survives native storage and reimport', () async {
      const note = '甲\u0000乙';
      final text = backup([
        {...firstRow(), 'note': note},
      ]);
      await repo.importBackup(text);
      expect((await repo.list()).single.note, note);
      expect((await repo.importBackup(text)).skipped, 1);
      expect(BackupCodec.decode(await repo.exportBackup()).single.note, note);
    });

    test('invalid local edits cannot write invalid duration or zone', () async {
      final entry = await repo.create(
        category: Category.reading,
        occurredAt: DateTime.now(),
        timeZoneID: 'UTC',
      );
      await expectLater(
        repo.update(
          entry,
          category: Category.exercise,
          occurredAt: entry.occurredAt,
          timeZoneID: 'UTC',
          durationMinutes: -1,
        ),
        throwsFormatException,
      );
      await expectLater(
        repo.create(
          category: Category.reading,
          occurredAt: DateTime.now(),
          timeZoneID: 'nonexistent',
        ),
        throwsFormatException,
      );
      expect(await repo.list(), [entry]);
    });

    test('shared files merge without deleting local-only entries; replay is idempotent', () async {
      final local = await repo.create(
        category: Category.friends,
        occurredAt: DateTime.now(),
        timeZoneID: 'UTC',
      );
      final duplicate = await repo.importBackup(fixture('duplicate'));
      expect([duplicate.inserted, duplicate.skipped], [1, 1]);
      final valid = await repo.importBackup(fixture('valid'));
      expect([valid.inserted, valid.skipped], [1, 1]);
      final replay = await repo.importBackup(fixture('valid'));
      expect([replay.inserted, replay.skipped], [0, 2]);
      final expected = [local, ...BackupCodec.decode(fixture('valid'))];
      expect(
        BackupCodec.decode(await repo.exportBackup()),
        unorderedEquals(expected),
      );
      await repo.importBackup(backup([]));
      expect(await repo.list(), unorderedEquals(expected));
    });

    test('valid shared fixture survives a repository round trip', () async {
      final inputPath = Platform.environment['DIARY_ROUNDTRIP_INPUT'];
      final source = inputPath == null
          ? fixture('valid')
          : await File(inputPath).readAsString();
      await repo.importBackup(source);
      await repo.close();
      repo = await open();
      final exported = await repo.exportBackup();
      expect(
        BackupCodec.decode(exported),
        unorderedEquals(BackupCodec.decode(fixture('valid'))),
      );
      final outputPath = Platform.environment['DIARY_ROUNDTRIP_OUTPUT'];
      if (outputPath != null) {
        await File(outputPath).writeAsString(exported, flush: true);
      }
    });

    for (final name in [
      'invalid-last',
      'unknown-version',
      'conflict',
      'v1-forbidden-workout',
      'v1-null-workout',
      'v1-forbidden-reading',
      'v2-valid-workout',
      'v2-mixed-entries',
      'v2-invalid-workout',
      'v2-forbidden-reading',
      'v3-mixed-entries',
      'v3-invalid-reading',
    ]) {
      test(
        '$name shared fixture leaves an existing database unchanged',
        () async {
          final local = await repo.create(
            category: Category.exercise,
            occurredAt: DateTime.now(),
            timeZoneID: 'UTC',
          );
          await expectLater(
            repo.importBackup(fixture(name)),
            throwsFormatException,
          );
          expect(await repo.list(), [local]);
        },
      );
    }

    test('database conflict after an insert rolls back the whole transaction, even after restart', () async {
      final entries = BackupCodec.decode(fixture('valid'));
      final local = DiaryEntry.fromJson({
        ...entries.last.toJson(),
        'note': '仅此设备保留的改动',
      });
      await repo.importBackup(BackupCodec.encode([local]));
      await expectLater(
        repo.importBackup(fixture('valid')),
        throwsFormatException,
      );
      await repo.close();
      repo = await open();
      expect(await repo.list(), [local]);
    });
  });
}
