import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:uuid/uuid.dart';

enum Category { reading, exercise, investment, friends, family }

final _uuidFormat = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
final _instantFormat = RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z$');
bool _zonesReady = false;

tz.Location _zone(String id) {
  if (!_zonesReady) {
    tzdata.initializeTimeZones();
    _zonesReady = true;
  }
  final zone = tz.timeZoneDatabase.locations[id];
  if (zone == null) throw FormatException('未知时区：$id');
  return zone;
}

tz.TZDateTime inEventZone(DateTime instant, String timeZoneID) =>
    tz.TZDateTime.from(instant, _zone(timeZoneID));

tz.TZDateTime eventLocalTime(DiaryEntry entry) =>
    inEventZone(entry.occurredAt, entry.timeZoneID);

/// Interpret picker fields in the event zone, not the current device zone.
/// Reject a skipped wall time (for example, during a spring DST transition).
tz.TZDateTime eventWallTime(
  String timeZoneID,
  int year,
  int month,
  int day,
  int hour,
  int minute,
) {
  final t = tz.TZDateTime(_zone(timeZoneID), year, month, day, hour, minute);
  if (t.year != year ||
      t.month != month ||
      t.day != day ||
      t.hour != hour ||
      t.minute != minute) {
    throw FormatException('此日期或时间在 $timeZoneID 不存在');
  }
  return t;
}

DateTime _canonicalInstant(DateTime dt) {
  final t = dt.toUtc();
  if (t.year < 1 || t.year > 9999) throw const FormatException('年份超出范围');
  return DateTime.utc(
    t.year,
    t.month,
    t.day,
    t.hour,
    t.minute,
    t.second,
    t.millisecond,
  );
}

DateTime _parseInstant(Object? value, String field) {
  if (value is String && _instantFormat.hasMatch(value)) {
    final dt = DateTime.tryParse(value);
    // Dart normalizes impossible dates (e.g. February 30); do not accept them.
    if (dt != null && dt.year >= 1 && dt.toIso8601String() == value) return dt;
  }
  throw FormatException('$field 必须为有效 UTC 日期，精确到三位毫秒');
}

final class DiaryEntry {
  final String id;
  final Category category;
  final DateTime occurredAt;
  final String timeZoneID;
  final String note;
  final int? durationMinutes;
  final DateTime createdAt;
  final DateTime updatedAt;

  DiaryEntry({
    required this.id,
    required this.category,
    required DateTime occurredAt,
    required this.timeZoneID,
    this.note = '',
    this.durationMinutes,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) : occurredAt = _canonicalInstant(occurredAt),
       createdAt = _canonicalInstant(createdAt),
       updatedAt = _canonicalInstant(updatedAt) {
    if (!_uuidFormat.hasMatch(id)) throw const FormatException('id 必须为小写 UUID');
    _zone(timeZoneID);
    final minutes = durationMinutes;
    if (minutes != null && (minutes < 1 || minutes > 2147483647)) {
      throw const FormatException('时长须在 1 到 2147483647 分钟之间');
    }
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'category': category.name,
    'occurredAt': occurredAt.toIso8601String(),
    'timeZoneID': timeZoneID,
    'note': note,
    'durationMinutes': durationMinutes,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory DiaryEntry.fromJson(Map<String, Object?> row) {
    String string(String key) {
      final v = row[key];
      if (v is! String) throw FormatException('$key 必须为字符串');
      return v;
    }

    final categoryName = string('category');
    final category = Category.values.asNameMap()[categoryName];
    if (category == null) throw FormatException('未知类别：$categoryName');
    final minutes = row['durationMinutes'];
    if (!row.containsKey('durationMinutes') ||
        (minutes != null && minutes is! int)) {
      throw const FormatException('durationMinutes 必须为整数或 null');
    }
    return DiaryEntry(
      id: string('id'),
      category: category,
      occurredAt: _parseInstant(row['occurredAt'], 'occurredAt'),
      timeZoneID: string('timeZoneID'),
      note: string('note'),
      durationMinutes: minutes as int?,
      createdAt: _parseInstant(row['createdAt'], 'createdAt'),
      updatedAt: _parseInstant(row['updatedAt'], 'updatedAt'),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DiaryEntry &&
      id == other.id &&
      category == other.category &&
      occurredAt == other.occurredAt &&
      timeZoneID == other.timeZoneID &&
      note == other.note &&
      durationMinutes == other.durationMinutes &&
      createdAt == other.createdAt &&
      updatedAt == other.updatedAt;

  @override
  int get hashCode => Object.hash(
    id,
    category,
    occurredAt,
    timeZoneID,
    note,
    durationMinutes,
    createdAt,
    updatedAt,
  );
}

int _newestFirst(DiaryEntry a, DiaryEntry b) {
  final cmp = b.occurredAt.compareTo(a.occurredAt);
  return cmp != 0 ? cmp : a.id.compareTo(b.id);
}

// UTC midnight is a civil-date key here, not an event instant. This avoids
// adding or subtracting 24 hours on a device day that crosses a DST change.
DateTime _civilDate(DateTime d) => DateTime.utc(d.year, d.month, d.day);

Map<String, List<DiaryEntry>> groupByDay(Iterable<DiaryEntry> entries) {
  final groups = SplayTreeMap<String, List<DiaryEntry>>(
    (a, b) => b.compareTo(a),
  );
  for (final entry in entries) {
    final day = _civilDate(eventLocalTime(entry))
        .toIso8601String()
        .split('T')
        .first;
    (groups[day] ??= []).add(entry);
  }
  for (final group in groups.values) {
    group.sort(_newestFirst);
  }
  return groups;
}

/// [today]'s year/month/day are the current device calendar date.
List<DiaryEntry> thisWeek(Iterable<DiaryEntry> entries, {DateTime? today}) {
  final date = _civilDate(today ?? DateTime.now());
  final monday = date.subtract(Duration(days: date.weekday - DateTime.monday));
  final next = monday.add(const Duration(days: 7));
  final selected = entries.where((entry) {
    final day = _civilDate(eventLocalTime(entry));
    return !day.isBefore(monday) && day.isBefore(next);
  });
  return groupByDay(selected).values.expand((group) => group).toList();
}

final class BackupCodec {
  static String encode(Iterable<DiaryEntry> entries) =>
      const JsonEncoder.withIndent('  ').convert({
        'schemaVersion': 1,
        'entries': entries.map((e) => e.toJson()).toList(),
      });

  /// Validate the entire file, including conflicting IDs within it. Identical
  /// copies remain in the list so the importer can report every skipped row.
  static List<DiaryEntry> decode(String text) {
    final root = jsonDecode(text);
    if (root is! Map<String, dynamic>) {
      throw const FormatException('备份必须为 JSON 对象');
    }
    if (root['schemaVersion'] is! int || root['schemaVersion'] != 1) {
      throw const FormatException('不支持的备份版本');
    }
    final rows = root['entries'];
    if (rows is! List) throw const FormatException('entries 必须为数组');
    final seen = <String, DiaryEntry>{};
    final entries = <DiaryEntry>[];
    for (final row in rows) {
      if (row is! Map<String, dynamic>) {
        throw const FormatException('记录必须为 JSON 对象');
      }
      // v1 ignores unknown keys, but detail keys are reserved even when null.
      if (row.containsKey('workout')) {
        throw const FormatException('v1 备份不能包含训练明细');
      }
      if (row.containsKey('reading')) {
        throw const FormatException('v1 备份不能包含阅读明细');
      }
      final entry = DiaryEntry.fromJson(row);
      final previous = seen.putIfAbsent(entry.id, () => entry);
      if (entry != previous) throw _conflict(entry.id);
      entries.add(entry);
    }
    return entries;
  }
}

FormatException _conflict(String id) => FormatException('同一 ID 的记录内容冲突：$id');

final class ImportResult {
  final int inserted;
  final int skipped;
  const ImportResult(this.inserted, this.skipped);
}

class DiaryRepository {
  final Database _db;
  DiaryRepository._(this._db);

  static Future<DiaryRepository> open({
    String? path,
    DatabaseFactory? factory,
  }) async {
    final dbFactory = factory ?? databaseFactory;
    final dbPath =
        path ?? p.join(await dbFactory.getDatabasesPath(), 'diary.sqlite');
    final db = await dbFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute('''CREATE TABLE entries (
          id TEXT PRIMARY KEY NOT NULL, category TEXT NOT NULL,
          occurredAt TEXT NOT NULL, timeZoneID TEXT NOT NULL, note TEXT NOT NULL,
          durationMinutes INTEGER CHECK(durationMinutes BETWEEN 1 AND 2147483647),
          createdAt TEXT NOT NULL, updatedAt TEXT NOT NULL
        )''');
        },
      ),
    );
    return DiaryRepository._(db);
  }

  // Some native SQLite drivers bind TEXT as NUL-terminated C strings. An
  // embedded NUL is legal in a JSON note; store that case as a byte buffer.
  static Map<String, Object?> _toRow(DiaryEntry entry) => {
    ...entry.toJson(),
    if (entry.note.contains('\u0000')) 'note': utf8.encode(entry.note),
  };

  static DiaryEntry _fromRow(Map<String, Object?> row) {
    final note = row['note'];
    return DiaryEntry.fromJson(
      note is Uint8List ? {...row, 'note': utf8.decode(note)} : row,
    );
  }

  Future<List<DiaryEntry>> list({Category? category}) async {
    final rows = await _db.query(
      'entries',
      where: category == null ? null : 'category = ?',
      whereArgs: category == null ? null : [category.name],
      orderBy: 'occurredAt DESC, id ASC',
    );
    return rows.map(_fromRow).toList();
  }

  Future<DiaryEntry> create({
    required Category category,
    required DateTime occurredAt,
    required String timeZoneID,
    String note = '',
    int? durationMinutes,
  }) async {
    final now = DateTime.now();
    final entry = DiaryEntry(
      id: const Uuid().v4(),
      category: category,
      occurredAt: occurredAt,
      timeZoneID: timeZoneID,
      note: note,
      durationMinutes: durationMinutes,
      createdAt: now,
      updatedAt: now,
    );
    await _db.insert('entries', _toRow(entry));
    return entry;
  }

  Future<DiaryEntry> update(
    DiaryEntry original, {
    required Category category,
    required DateTime occurredAt,
    required String timeZoneID,
    String note = '',
    int? durationMinutes,
  }) async {
    final entry = DiaryEntry(
      id: original.id,
      createdAt: original.createdAt,
      category: category,
      occurredAt: occurredAt,
      timeZoneID: timeZoneID,
      note: note,
      durationMinutes: durationMinutes,
      updatedAt: DateTime.now(),
    );
    final changed = await _db.update(
      'entries',
      _toRow(entry),
      where: 'id = ?',
      whereArgs: [entry.id],
    );
    if (changed != 1) throw StateError('找不到要编辑的记录');
    return entry;
  }

  Future<void> delete(String id) async {
    await _db.delete('entries', where: 'id = ?', whereArgs: [id]);
  }

  Future<String> exportBackup() async => BackupCodec.encode(await list());

  Future<ImportResult> importBackup(String json) async {
    final incoming = BackupCodec.decode(json);
    return _db.transaction((txn) async {
      var inserted = 0;
      for (final entry in incoming) {
        final rows = await txn.query(
          'entries',
          where: 'id = ?',
          whereArgs: [entry.id],
        );
        if (rows.isEmpty) {
          await txn.insert('entries', _toRow(entry));
          inserted++;
        } else if (_fromRow(rows.single) != entry) {
          throw _conflict(entry.id);
        }
      }
      return ImportResult(inserted, incoming.length - inserted);
    });
  }

  Future<void> close() => _db.close();
}
