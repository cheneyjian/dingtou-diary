# 定投日记

做完一件值得继续的小事，打开手机，选「读书」「健身」「投资」「帮朋友」或「陪家人」，不写字也能留下一条记录。一周后，再看看时间和心力花在了哪里。这是生活日记，不是投资理财应用。

## 客户端

移动端优先：手机独立完成记录、补记、整理、回顾和备份，无需配对 Mac。Flutter 和原生都是独立客户端，不是同一 App 里的两种模式。Mac 是辅助客户端，不是手机首发的前置条件。

| 工程 | 运行目标 | 实现 |
|---|---|---|
| [`apps/flutter`](apps/flutter/) | iOS、Android | Flutter / Dart |
| [`apps/apple`](apps/apple/) | iOS、macOS | SwiftUI / SwiftData |
| [`apps/android`](apps/android/) | Android | Kotlin / Jetpack Compose / Room |

同一手机上的两个版本各用自己的本地存储。三端可以通过 [v1 JSON 备份](spec/backup-v1.md) 交换普通日记，包括没有明细的读书和健身记录。

Apple 端按整份备份的内容选版本：有阅读明细用 [v3](spec/backup-v3.md)，可同时保留训练明细；只有训练明细和普通日记时用 [v2](spec/backup-v2.md)；无明细用 v1。Flutter 和 Android 原生端只支持 v1，整份拒绝 v2、v3，不会跳过明细只导入普通日记。v1 记录不能出现 `workout` 或 `reading` 键，v2 记录不能出现 `reading` 键，即使值为 `null` 也不行。

**导入不是同步**，一台设备删掉记录不会让另一台也删除。文件不加密，分享前请检查内容。无需注册，不向项目方发送日记。系统级备份和用户选择的文件存储服务取决于设备设置。

## Apple 端：从回顾找回原文

在「回顾」选择「近 30 天」或「近 90 天」，有合适的记录时可展开「自我观察」。例如，看看同一本书同一轮阅读里先后留下的两段感想，或对照同一动作两次训练的首组。点日期旁的片段可打开原始记录。切换类别会同步缩小取样范围。

有阅读感想时，先回看同一轮里不同日期的两段原文，只有一段也可以重读。只有书签时，问题会围绕读到的内容，不假定想法已经改变。陪伴家人等生活日记优先回看具体经历。

观察只在本机按规则选取，不另存副本，也不替你下结论。「最近 14 天没有新记录」只描述这本书的日记，不能说明没有读书。

## 开发与验收

在对应工程目录运行：

- Flutter：使用 Flutter SDK（含 Dart）执行 `flutter pub get`、`flutter analyze`、`flutter test`，连接手机或模拟器后执行 `flutter run`。
- Apple：用 Xcode 打开 `apps/apple` 下的 Xcode 工程，选择 iPhone Simulator 或 My Mac 并运行；真机签名使用自己的开发团队。
- Android 原生：Android Studio 打开 `apps/android` 并同步；命令行使用 JDK 17，在该目录运行 `./gradlew testDebugUnitTest assembleDebug`。

[手机优先验收清单](docs/MOBILE-QA.md) · [当前进度与验证状态](docs/PROGRESS.md) · [贡献指南](CONTRIBUTING.md) · [MIT 许可证](LICENSE)
