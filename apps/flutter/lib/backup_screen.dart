part of 'screens.dart';

class _BackupScreen extends StatefulWidget {
  const _BackupScreen({required this.repository, required this.services});
  final DiaryRepository repository;
  final DeviceServices services;
  @override
  State<_BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<_BackupScreen> {
  bool busy = false;
  String? outcome;
  void _finish(String message) {
    if (mounted) {
      setState(() {
        busy = false;
        outcome = message;
      });
    }
  }

  Future<void> _import() async {
    setState(() {
      busy = true;
      outcome = null;
    });
    try {
      final bytes = await widget.services.pickBackup();
      if (bytes == null) {
        _finish('已取消导入。');
        return;
      }
      final result = await widget.repository.importBackup(utf8.decode(bytes));
      _finish('导入完成：新增 ${result.inserted} 条，跳过 ${result.skipped} 条相同记录。');
    } on FormatException catch (e) {
      final reason = e.message.contains('冲突')
          ? '相同 ID 的记录内容冲突'
          : e.message.contains('版本')
          ? '不支持的备份版本'
          : '文件格式或记录内容无效';
      _finish('导入失败：$reason。原有记录未更改。');
    } catch (_) {
      _finish('导入失败，未更改原有记录。请检查文件后重试。');
    }
  }

  Future<void> _export() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('导出明文备份？'),
        content: const Text('备份文件没有加密，拿到文件的人可以阅读全部记录。请只保存到可信的位置，谨慎分享。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('继续导出'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (ok != true) {
      _finish('已取消导出。');
      return;
    }
    setState(() {
      busy = true;
      outcome = null;
    });
    try {
      final bytes = Uint8List.fromList(
        utf8.encode(await widget.repository.exportBackup()),
      );
      final saved = await widget.services.saveBackup(bytes);
      _finish(saved ? '备份已导出。' : '已取消导出。');
    } catch (_) {
      _finish('导出失败。请检查保存位置后重试。');
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('备份与迁移')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const _Heading('仅保存在此设备'),
            const Text('换设备前请导出 JSON 文件，再到另一台设备导入。文件搬运不是自动同步，也不会传播删除。'),
            const _Heading('导出全部记录'),
            const Text('备份包含所有类别的原文、时间和时区，以明文保存。'),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: busy ? null : _export,
              icon: const Icon(Icons.file_upload_outlined),
              label: const Text('导出备份'),
            ),
            const _Heading('合并已有备份'),
            const Text('相同记录会跳过。有冲突或文件无效时，整份备份都不会写入。'),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: busy ? null : _import,
              icon: const Icon(Icons.file_download_outlined),
              label: const Text('导入备份'),
            ),
            if (busy) const LinearProgressIndicator(),
            if (outcome != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Semantics(liveRegion: true, child: Text(outcome!)),
              ),
          ],
        ),
      ),
    ),
  );
}
