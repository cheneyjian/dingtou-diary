# 定投日记 · Flutter 移动版

首页点「读书／健身／帮朋友／陪家人」，再点「保存」即可记一条。文字和时长都不是必填；可以补记发生日期、时刻与时区。时间线按发生地的自然日分组，本周从设备当前日期所在周的周一开始。点记录可修改或删除。

日记保存在本机 SQLite，不需要账户或网络。右上角「备份与迁移」通过系统文件选择器读写 UTF-8 JSON。导出的是**未加密的全部日记**；导入是合并，不是同步或替换：相同记录跳过，同 ID 不同内容或无效文件整批拒绝。

## 构建和运行

从本目录执行，使用 PATH 上的 Flutter 3.50.1 / Dart 3.14 或兼容版本。iOS 需要 macOS、Xcode 和 iOS 15+；模拟器不要求开发者签名，真机需自行在 Xcode 配置签名。Android 需要 JDK 17、Android SDK 36（另装插件使用的 SDK 35）、NDK 27.1.12297006；设备为 API 24+。使用标准的本地 `JAVA_HOME`、`ANDROID_HOME` 等设置，不必修改源码。

```sh
flutter pub get
flutter analyze
flutter test
flutter devices
flutter run -d <device-id>
flutter build ios --simulator
flutter build apk --debug
```

Flutter 与原生客户端的沙箱彼此独立，即使装在同一设备也不会读取对方的库：

| 目标 | 应用标识 |
| --- | --- |
| iOS | `org.dingtoudiary.flutterapp.dingtouDiary` |
| Android | `org.dingtoudiary.flutterapp.dingtou_diary` |

## 验收

- 主机测试使用系统 SQLite 和仓库共享的 [`spec/fixtures`](../../spec/fixtures)；请保留目录结构。覆盖数据库关闭重开、字段校验、重复导入、冲突回滚和事件发生地的周界。
- `flutter test integration_test/offline_diary_test.dart -d <device-id>` 使用隔离的临时库，实际调用设备时区和 SQLite。验证连续两步保存、重开数据库及手机周回顾，不接触已有日记。
- 手工验收：在断网手机各记四类、再读书一次。杀掉应用重开，筛选应见两条读书；打开本周原文修改或删除，核对小结。选系统键盘输入备注时，「保存」仍应可点击。
- 文件互通：在系统文件选择器里导出，换另一客户端导入，原样导出回来；用 [`spec/check_roundtrip.py`](../../spec/check_roundtrip.py) 核对全部字段，再验证重复、冲突与取消。不要用真实日记作测试样例。
