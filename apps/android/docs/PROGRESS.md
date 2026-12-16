目标：独立 Android Compose + Room 离线日记，仅修改 apps/android。
验收：四类增删改查、发生地自然日筛选与周计数、v1 文件事务合并与导出；共享样例测试、APK 构建、设备可用时启动。
已完成：官方 Gradle 8.14.3 wrapper、Compose 手机录入/补记/回顾/备份、Room CRUD 与事务合并、五个共享 fixture 的 JVM 和设备测试定义。
验证：:app:assembleDebug 开始执行，生成 Room DAO 和事务代码；因磁盘仅余约 1 GiB 主动停止，无 APK。未运行 JVM 或设备测试；adb 未发现设备，SDK 缺少 emulator。
下一步：空间充足后运行 ./gradlew testDebugUnitTest assembleDebug；在空白测试设备上执行 connectedDebugAndroidTest 和紧凑手机操作验收。
