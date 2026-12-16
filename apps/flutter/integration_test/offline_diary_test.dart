import 'package:dingtou_diary/device_services.dart';
import 'package:dingtou_diary/diary.dart';
import 'package:dingtou_diary/main.dart';
import 'package:dingtou_diary/screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

// Run on a mobile target. The production app's database is never opened.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('手机两步保存全部类别，重开数据库后回顾本周', (tester) async {
    final path = p.join(
      await getDatabasesPath(),
      'smoke-${DateTime.now().microsecondsSinceEpoch}.sqlite',
    );
    var repo = await DiaryRepository.open(path: path);
    addTearDown(() async {
      await repo.close();
      await deleteDatabase(path);
    });
    Future<void> showDiary() => tester.pumpWidget(
      DiaryApp(
        home: DiaryHome(
          repository: repo,
          services: const MobileDeviceServices(),
        ),
      ),
    );
    Future<void> waitFor(bool Function() ready) async {
      for (var i = 0; i < 100 && !ready(); i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(ready(), isTrue, reason: '等待手机界面更新超时');
    }

    await showDiary();
    for (final category in [...Category.values, Category.reading]) {
      final add = find.byKey(ValueKey('add-${category.name}'));
      await tester.ensureVisible(add);
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pumpAndSettle();
      final save = find.byKey(const ValueKey('save-entry'));
      await waitFor(
        () =>
            save.evaluate().isNotEmpty &&
            tester.widget<FilledButton>(save).onPressed != null,
      );
      await tester.tap(save);
      await waitFor(() => save.evaluate().isEmpty);
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(const SizedBox());
    await repo.close();
    repo = await DiaryRepository.open(path: path);
    expect(await repo.list(), hasLength(Category.values.length + 1));
    expect(await repo.list(category: Category.reading), hasLength(2));
    await showDiary();
    await tester.tap(find.text('本周'));
    await waitFor(() => find.text('读书 2 条').evaluate().isNotEmpty);
    for (final label in ['健身', '投资', '帮朋友', '陪家人']) {
      expect(find.text('$label 1 条'), findsOneWidget);
    }
  });
}
