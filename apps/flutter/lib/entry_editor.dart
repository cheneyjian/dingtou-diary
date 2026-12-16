part of 'screens.dart';

class _EditOutcome {
  const _EditOutcome(this.entry);
  final DiaryEntry? entry;
}

class _EntryEditor extends StatefulWidget {
  const _EntryEditor({
    required this.repository,
    required this.services,
    required this.category,
    required this.initialInstant,
    this.entry,
  });
  final DiaryRepository repository;
  final DeviceServices services;
  final Category category;
  final DateTime initialInstant;
  final DiaryEntry? entry;
  @override
  State<_EntryEditor> createState() => _EntryEditorState();
}

class _EntryEditorState extends State<_EntryEditor> {
  late Category category = widget.category;
  late DateTime instant = widget.initialInstant;
  late final note = TextEditingController(text: widget.entry?.note);
  late final minutes = TextEditingController(
    text: widget.entry?.durationMinutes?.toString(),
  );
  String? zone, problem;
  bool saving = false, zoneFailed = false;
  @override
  void initState() {
    super.initState();
    zone = widget.entry?.timeZoneID;
    if (zone == null) _deviceZone();
  }

  Future<void> _deviceZone() async {
    try {
      final id = await widget.services.localZone();
      inEventZone(instant, id); // Never silently record using the wrong zone.
      if (mounted) setState(() => zone = id);
    } catch (_) {
      if (mounted) setState(() => zoneFailed = true);
    }
  }

  @override
  void dispose() {
    note.dispose();
    minutes.dispose();
    super.dispose();
  }

  DateTime get wall => inEventZone(instant, zone!);
  void _applyWall(DateTime day, TimeOfDay time, String id) {
    try {
      final value = eventWallTime(
        id,
        day.year,
        day.month,
        day.day,
        time.hour,
        time.minute,
      );
      setState(() {
        instant = value.toUtc();
        zone = id;
        problem = null;
      });
    } on FormatException catch (e) {
      setState(() => problem = e.message);
    }
  }

  Future<void> _pickDate() async {
    final w = wall;
    final result = await showDatePicker(
      context: context,
      initialDate: DateTime(w.year, w.month, w.day),
      firstDate: DateTime(1),
      lastDate: DateTime(9999, 12, 31),
      helpText: '选择发生日期',
    );
    if (result != null &&
        mounted &&
        (result.year != w.year ||
            result.month != w.month ||
            result.day != w.day)) {
      _applyWall(result, TimeOfDay.fromDateTime(w), zone!);
    }
  }

  Future<void> _pickTime() async {
    final w = wall;
    final result = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(w),
      helpText: '选择发生时间',
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (result != null &&
        mounted &&
        (result.hour != w.hour || result.minute != w.minute)) {
      _applyWall(w, result, zone!);
    }
  }

  Future<void> _chooseZone() async {
    // Ensure the IANA database is loaded even if the platform lookup failed.
    inEventZone(instant, 'UTC');
    final next = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => _ZonePicker(current: zone)),
    );
    if (next == null || !mounted || next == zone) return;
    if (zone == null) {
      setState(() {
        zone = next;
        zoneFailed = false;
      });
      return;
    }
    // The user enters the clock time seen at the event location, then chooses that location.
    final w = wall;
    _applyWall(w, TimeOfDay.fromDateTime(w), next);
  }

  Future<void> _save() async {
    if (saving || zone == null) return;
    final raw = minutes.text.trim();
    final duration = int.tryParse(raw);
    if (raw.isNotEmpty &&
        (!RegExp(r'^\d+$').hasMatch(raw) ||
            duration == null ||
            duration < 1 ||
            duration > 2147483647)) {
      setState(() => problem = '时长请填 1 到 2147483647 之间的整数，或留空。');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      saving = true;
      problem = null;
    });
    try {
      final entry = widget.entry;
      final saved = entry == null
          ? await widget.repository.create(
              category: category,
              occurredAt: instant,
              timeZoneID: zone!,
              note: note.text,
              durationMinutes: duration,
            )
          : await widget.repository.update(
              entry,
              category: category,
              occurredAt: instant,
              timeZoneID: zone!,
              note: note.text,
              durationMinutes: duration,
            );
      if (mounted) Navigator.pop(context, _EditOutcome(saved));
    } catch (_) {
      if (mounted) {
        setState(() {
          saving = false;
          problem = '保存失败，输入内容仍在。请重试。';
        });
      }
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除这条记录？'),
        content: const Text('记录会从此设备移除，无法撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => saving = true);
    try {
      await widget.repository.delete(widget.entry!.id);
      if (mounted) Navigator.pop(context, const _EditOutcome(null));
    } catch (_) {
      if (mounted) {
        setState(() {
          saving = false;
          problem = '删除失败，请重试。';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = zone == null ? null : wall;
    return PopScope(
      canPop: !saving,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.entry == null ? '记一条${category.label}' : '编辑记录'),
          actions: [
            if (widget.entry != null)
              IconButton(
                tooltip: '删除记录',
                onPressed: saving ? null : _delete,
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  children: [
                    if (widget.entry != null)
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final c in Category.values)
                            ChoiceChip(
                              label: Text(c.label),
                              selected: c == category,
                              onSelected: (_) => setState(() => category = c),
                            ),
                        ],
                      ),
                    TextField(
                      key: const ValueKey('entry-note'),
                      controller: note,
                      minLines: 2,
                      maxLines: 6,
                      decoration: InputDecoration(
                        labelText: '随记（选填）',
                        hintText: category.prompt,
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    if (category == Category.exercise ||
                        widget.entry?.durationMinutes != null ||
                        minutes.text.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('entry-minutes'),
                        controller: minutes,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: '时长（选填）',
                          suffixText: '分钟',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ],
                    const _Heading('发生时间'),
                    if (w != null) ...[
                      Wrap(
                        spacing: 8,
                        children: [
                          OutlinedButton.icon(
                            key: const ValueKey('event-date'),
                            onPressed: _pickDate,
                            icon: const Icon(Icons.calendar_today_outlined),
                            label: Text(_date(w)),
                          ),
                          OutlinedButton.icon(
                            key: const ValueKey('event-time'),
                            onPressed: _pickTime,
                            icon: const Icon(Icons.schedule),
                            label: Text(_clock(w)),
                          ),
                        ],
                      ),
                      ListTile(
                        key: const ValueKey('event-zone'),
                        contentPadding: EdgeInsets.zero,
                        title: const Text('发生地时区'),
                        subtitle: Text(zone!),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _chooseZone,
                      ),
                      const Text('补记时，按发生地的日期和时间填写。'),
                    ] else if (zoneFailed)
                      TextButton(
                        onPressed: _chooseZone,
                        child: const Text('未能获取设备时区，点此选择发生地'),
                      )
                    else
                      const Text('正在获取设备时区…'),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (problem != null)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          problem!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    FilledButton.icon(
                      key: const ValueKey('save-entry'),
                      onPressed: zone == null || saving ? null : _save,
                      icon: const Icon(Icons.check),
                      label: Text(saving ? '处理中…' : '保存'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ZonePicker extends StatefulWidget {
  const _ZonePicker({this.current});
  final String? current;
  @override
  State<_ZonePicker> createState() => _ZonePickerState();
}

class _ZonePickerState extends State<_ZonePicker> {
  String search = '';
  late final zones = (tz.timeZoneDatabase.locations.keys.toList()..sort());
  @override
  Widget build(BuildContext context) {
    final list =
        <String>{
              if (widget.current != null) widget.current!,
              'UTC',
              'Asia/Shanghai',
              ...zones,
            }
            .where((s) => s.toLowerCase().contains(search.trim().toLowerCase()))
            .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('选择发生地时区')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: TextField(
                decoration: const InputDecoration(
                  labelText: '搜索时区',
                  hintText: '例如 Asia/Shanghai',
                  border: OutlineInputBorder(),
                ),
                onChanged: (value) => setState(() => search = value),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text('更改时区会保留表盘时间，按新时区重新确定发生时刻。'),
            ),
            if (list.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('没有匹配的时区'),
              ),
            Expanded(
              child: ListView.builder(
                itemCount: list.length,
                itemBuilder: (context, i) => ListTile(
                  title: Text(list[i]),
                  trailing: list[i] == widget.current
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () => Navigator.pop(context, list[i]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
