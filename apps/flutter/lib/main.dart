import 'package:material_ui/material_ui.dart';

import 'device_services.dart';
import 'diary.dart';
import 'screens.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const DiaryApp());
}

class DiaryApp extends StatelessWidget {
  const DiaryApp({super.key, this.home});
  final Widget? home;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: '定投日记',
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff326254)),
    ),
    home: home ?? const _OpenDiary(),
  );
}

class _OpenDiary extends StatefulWidget {
  const _OpenDiary();
  @override
  State<_OpenDiary> createState() => _OpenDiaryState();
}

class _OpenDiaryState extends State<_OpenDiary> {
  late Future<DiaryRepository> _database = DiaryRepository.open();

  @override
  Widget build(BuildContext context) => FutureBuilder<DiaryRepository>(
    future: _database,
    builder: (context, snapshot) {
      if (snapshot.hasData) {
        return DiaryHome(
          repository: snapshot.requireData,
          services: const MobileDeviceServices(),
        );
      }
      if (snapshot.hasError) {
        return Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('无法打开本机日记。请检查设备存储空间。'),
                TextButton(
                  onPressed: () =>
                      setState(() => _database = DiaryRepository.open()),
                  child: const Text('重试'),
                ),
              ],
            ),
          ),
        );
      }
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    },
  );
}
