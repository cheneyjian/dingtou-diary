import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;

import 'device_services.dart';
import 'diary.dart';

part 'entry_editor.dart';
part 'backup_screen.dart';

extension _CategoryText on Category {
  String get label => switch (this) {
    Category.reading => '读书',
    Category.exercise => '健身',
    Category.investment => '投资',
    Category.friends => '帮朋友',
    Category.family => '陪家人',
  };
  IconData get icon => switch (this) {
    Category.reading => Icons.menu_book_outlined,
    Category.exercise => Icons.directions_run,
    Category.friends => Icons.volunteer_activism_outlined,
    Category.investment => Icons.trending_up,
    Category.family => Icons.cottage_outlined,
  };
  String get prompt => switch (this) {
    Category.reading => '哪句话想留下？',
    Category.exercise => '今天做了什么运动？',
    Category.friends => '帮上了什么忙？',
    Category.investment => '这次投资有什么值得记下？',
    Category.family => '一起做了什么？',
  };
}

String _date(DateTime time) =>
    '${time.year.toString().padLeft(4, '0')}-${_two(time.month)}-${_two(time.day)}';
String _two(int n) => n.toString().padLeft(2, '0');
String _clock(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

class DiaryHome extends StatefulWidget {
  const DiaryHome({
    super.key,
    required this.repository,
    required this.services,
    this.now,
  });
  final DiaryRepository repository;
  final DeviceServices services;
  final DateTime Function()? now;
  @override
  State<DiaryHome> createState() => _DiaryHomeState();
}

class _DiaryHomeState extends State<DiaryHome> with WidgetsBindingObserver {
  int tab = 0;
  Category? filter, weeklyFilter;
  late Future<List<DiaryEntry>> records;
  DateTime get now => widget.now?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    records = widget.repository.list();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      setState(() {}); // Re-evaluate the device's current week.
    }
  }

  void reload() {
    final next = widget.repository.list();
    setState(() {
      records = next;
    });
  }

  Future<void> edit(Category category, [DiaryEntry? entry]) async {
    // A previous save's snackbar must not follow the editor and cover Save.
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    final saved = await Navigator.of(context).push<_EditOutcome>(
      MaterialPageRoute(
        builder: (_) => _EntryEditor(
          repository: widget.repository,
          services: widget.services,
          category: category,
          entry: entry,
          initialInstant: entry?.occurredAt ?? now,
        ),
      ),
    );
    if (!mounted || saved == null) return;
    reload();
    final changed = saved.entry;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(changed == null ? '已删除记录' : '已保存记录'),
          action: changed == null
              ? null
              : SnackBarAction(
                  label: '修改',
                  onPressed: () => edit(changed.category, changed),
                ),
        ),
      );
  }

  Future<void> backup() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _BackupScreen(
          repository: widget.repository,
          services: widget.services,
        ),
      ),
    );
    if (mounted) reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(['定投日记', '时间线', '本周小结'][tab]),
        actions: [
          IconButton(
            tooltip: '备份与迁移',
            icon: const Icon(Icons.folder_copy_outlined),
            onPressed: backup,
          ),
        ],
      ),
      body: SafeArea(
        child: FutureBuilder<List<DiaryEntry>>(
          future: records,
          builder: (context, snapshot) {
            if (tab == 0) return _home(snapshot);
            if (snapshot.hasError) return Center(child: _retry());
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final all = snapshot.data!;
            final weekly = tab == 2;
            final items = weekly ? thisWeek(all, today: now) : all;
            final selected = weekly ? weeklyFilter : filter;
            void select(Category? c) => setState(() {
              if (weekly) {
                weeklyFilter = c;
              } else {
                filter = c;
              }
            });
            final groups = groupByDay(
              items.where((e) => selected == null || selected == e.category),
            );
            final rows = <Object>[
              for (final group in groups.entries) ...[
                group.key,
                ...group.value,
              ],
            ];
            return ListView.builder(
              key: PageStorageKey('review-$tab-${selected?.name}'),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              itemCount: 1 + (rows.isEmpty ? 1 : rows.length),
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (weekly)
                        Text(
                          _weekRange(now),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      Text(weekly ? '按发生地日期统计，点类别查看原文。' : '按发生地日期，从近到远排列。'),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final c in <Category?>[null, ...Category.values])
                            ChoiceChip(
                              key: ValueKey('filter-${c?.name ?? 'all'}'),
                              label: Text(
                                c == null
                                    ? '全部'
                                    : weekly
                                    ? '${c.label} ${items.where((e) => e.category == c).length} 条'
                                    : c.label,
                              ),
                              selected: c == selected,
                              onSelected: (_) => select(c),
                            ),
                        ],
                      ),
                      if (weekly) const _Heading('本周原文'),
                    ],
                  );
                }
                if (rows.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: Text(
                      weekly
                          ? '本周还没有${selected?.label ?? ''}记录。'
                          : '还没有${selected?.label ?? ''}记录。',
                    ),
                  );
                }
                final row = rows[i - 1];
                if (row is String) return _Heading(row);
                return _entryTile(row as DiaryEntry);
              },
            );
          },
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.edit_note), label: '随手记'),
          NavigationDestination(
            icon: Icon(Icons.view_agenda_outlined),
            label: '时间线',
          ),
          NavigationDestination(
            icon: Icon(Icons.date_range_outlined),
            label: '本周',
          ),
        ],
      ),
    );
  }

  Widget _retry() => TextButton.icon(
    onPressed: reload,
    icon: const Icon(Icons.refresh),
    label: const Text('读取记录失败，点此重试'),
  );

  Widget _home(AsyncSnapshot<List<DiaryEntry>> snapshot) {
    final recent = snapshot.data?.firstOrNull;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Text('记一件刚做的小事', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 4),
        const Text('选一个类别就能记，不必写感想。'),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) => Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final c in Category.values)
                SizedBox(
                  width: (constraints.maxWidth - 10) / 2,
                  child: Card(
                    margin: EdgeInsets.zero,
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: ValueKey('add-${c.name}'),
                      onTap: () => edit(c),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              c.icon,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              c.label,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const _Heading('最近一次'),
        if (snapshot.hasError)
          _retry()
        else if (recent != null)
          _entryTile(recent)
        else if (snapshot.hasData)
          const Text('记下第一件事，它就会出现在这里。'),
        const SizedBox(height: 20),
        const Text('仅保存在此设备，不会自动同步。'),
      ],
    );
  }

  Widget _entryTile(DiaryEntry e) {
    final t = eventLocalTime(e);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        key: ValueKey('entry-${e.id}'),
        title: Text('${e.category.label} · ${_clock(t)}'),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (e.note.isNotEmpty) Text(e.note),
            if (e.durationMinutes != null) Text('${e.durationMinutes} 分钟'),
            Text(
              '${tab == 0 ? '${_date(t)} · ' : ''}${e.timeZoneID}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => edit(e.category, e),
      ),
    );
  }
}

String _weekRange(DateTime date) {
  final monday = DateTime.utc(
    date.year,
    date.month,
    date.day - date.weekday + 1,
  );
  return '${_date(monday)} 至 ${_date(monday.add(const Duration(days: 6)))}';
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Semantics(
      header: true,
      child: Text(text, style: Theme.of(context).textTheme.titleMedium),
    ),
  );
}
