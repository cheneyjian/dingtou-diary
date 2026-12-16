目标：iOS 17 / macOS 14 原生离线「定投日记」，iPhone 优先。
验收标准：四类免输入保存、修改/删除、分类时间线和本周原文、系统文件备份、共享契约测试、两端交互验证。
已完成：同一 SwiftUI + SwiftData app target、文件面板、星期一/发生地日期分组、Mac 三栏及快捷键、共享样例及 XCTest / XCUITest。
已验证：Xcode 26.2 成功构建、安装并启动 iPhone 16e 模拟器版本；截屏确认首页类别、筛选、周小结及备份入口。独立 macOS XCTest 运行 6 项存储/契约测试，0 失败。
未验证：完整 xcodebuild test、UI 重启流程、跨端文件互导、VoiceOver、真机。Mac app 初次构建缺开发团队；改用本机临时签名后尚未重试。最终字号布局调整及新增周测试也未重新构建。
下一步：待磁盘空间恢复，先跑 iPhone scheme 全部测试，再在 Mac 构建/测试/启动；手测系统文件面板与辅助功能。
