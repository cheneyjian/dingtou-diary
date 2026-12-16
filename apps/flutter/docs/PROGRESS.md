目标：仅在 Flutter 子项目中实现获批的离线日记 MVP。
验收：iOS/Android 独立标识；SQLite CRUD、筛选、周复盘、系统文件备份；验证共享样例、测试和可行的构建运行。
已完成：双平台独立标识、SQLite CRUD、两步记录、编辑补记、分类时间线、发生地周回顾、系统文件导入导出与明文提醒。
已验证：flutter analyze --no-pub 通过；持久层首次执行 13 项测试通过，含 5 个共享 fixture、重开数据库与事务回滚。iOS 工程与 plist 语法通过。
待验证：磁盘仅约 1 GiB，已暂停 Gradle；未完成 APK 或 iOS 构建、设备启动、真实文件选择器或跨客户端迁移。
下一步：空间足够后运行完整 flutter test（含小屏键盘与新增的导出样例测试），并在两端运行 integration_test/offline_diary_test.dart 和文件互导。
