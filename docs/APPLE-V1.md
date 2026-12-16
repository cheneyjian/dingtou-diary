# 定投日记：Apple 首版开发建议

> 历史调研：本文最初按「Apple 优先」讨论选型。当前范围已改为**移动端优先，Flutter 和原生都开发**，以 [项目说明](../README.md) 和 [进度](PROGRESS.md) 为准。文中的 SwiftUI 建议仍适用于 Apple 原生工程。

这里的「定投」是持续投入时间和心力，不是投资理财。首版要回答两个问题：做完一件小事，用户愿不愿意记？一周后，记录能不能帮用户想起值得继续做的事？以下是方案，不是已经实现的功能。

## 产品：一件事一条，而不是一天四项任务

- 首页直接显示「读书、健身、帮朋友、陪家人」。点类别，默认时间为现在，再点保存即可。不强制写标题、时长或感想；允许补记，同一天同类可有多条。
- 输入提示按情境变化：读书可以写「哪句话想留下？」；健身可以补分钟数；帮朋友可以写「帮上了什么忙？」；陪家人可以写「一起做了什么？」。不读通讯录，不要求给一段关系计时。首版四类固定，不做复杂模板。
- 回顾页以事件为主，按天倒序，支持筛选、编辑、删除。本周小结展示四类的条数和原文入口，不用时长给四类排名；不做断签惩罚、社交动态、AI 点评或金融收益隐喻。
- iPhone 为随手记优化：首页选类别、单手保存、保存后可立即修改。Mac 为回顾和整理优化：侧栏类别、记录列表和详情；`⌘N` 新建，保存有键盘路径。复用编辑器和数据逻辑，不强求两个窗口长得一样。

## 技术决策

| 决策 | 推荐及适用边界 |
| --- | --- |
| Apple 客户端 | Xcode Multiplatform App + SwiftUI，同一 App target 原生运行在 iOS 和 macOS。导航、命令和窗口行为按平台实现。Apple Food Truck 提供可阅读的同类工程，不必照搬其业务架构。 |
| 本地存储 | 建议部署下限从 iOS 17 / macOS 14 起评估，使用 SwiftData；单实体、两端原生、无第三方数据库依赖。将增删改查留在一个具体的存储组件里，不先做插件框架。若用户需要更老的 OS 或团队决定用 SQL 维护跨端迁移，再评估 SQLite/GRDB。 |
| 未来全端 | 共用的是记录定义、备份规范、样例和验收测试数据，不承诺在 Android/Web 复用 SwiftUI 或直接读取 SwiftData 数据库。若 Android/Web 已排期与 Apple 同期交付，改评估 Flutter：一套 UI 投入可覆盖更多平台，代价是仍须分别验收 Mac 键盘、窗口和无障碍体验。 |
| 跨设备 | 本地内测先用 JSON 导出/导入验证 iPhone → Mac，不做账号或后台。界面写明「仅保存在此设备」，不能宣传成自动同步。如果手机记、Mac 看是公开首发的核心承诺，则把同 Apple ID 的可选 iCloud 同步提到公开发布前；本地模式始终不依赖 iCloud 权限。 |

### 最小数据契约

每条记录有 `id`（UUID）、`category`（稳定值 `reading/exercise/friends/family`，不存中文界面词作为枚举）、`occurredAt`（事件时刻）、`timeZoneID`（记录发生地时区）、`note`、可空的 `durationMinutes`、`createdAt` 和 `updatedAt`。历史列表按事件发生地的自然日分组，以免旅行后记录换天；本周小结沿用相同口径。示例：「周日下午陪妈妈散步」可以只有类别与时间，也可以补一句原话，条数都是一条。

独立的 JSON 传输类型包含顶层 `schemaVersion`。附一份不含真人数据的示例文件。导入先校验整份文件，再一次性写入；同 ID 同内容跳过，同 ID 不同内容提示冲突，不静默覆盖；未知大版本拒绝且保持原库不变。导出是明文，应在分享前提醒。文件搬运不传播删除，也不是双向同步协议。

## 开源交付与里程碑

1. **可运行的最小切片**：一个 Apple 工程、一套样例和测试；两个平台均能新增、重启后读取、修改、删除。README 写明 Xcode 版本、运行 scheme、最低系统及签名要求；模拟器和 Mac 本地构建不要求贡献者配置维护者的云容器。
2. **能迁移、能回顾的内测版**：上时间线、分类筛选、周回顾与文件往返。请 3–5 位试用者用自己的设备各记一周；观察是否能在约 10 秒内不打字记完一条，以及能否在周末找到一件想继续做的事。这是验证目标，不是已有测试结果。
3. **可公开发行**：建议宽松许可 MIT（由维护者确认），附 LICENSE、CONTRIBUTING、隐私说明、构建步骤；不提交证书、私钥、个人 Team ID 配置和真实日记。CI 在 macOS runner 构建两端、运行模型与备份测试。若纳入 iCloud，独立配置 entitlement 和容器，做好迁移、离线冲突和失败状态测试，再开放；CloudKit 不是未来全端唯一数据接口。

### 发布前验收清单

- 飞行模式下，四类各记一条；同日再记第二次读书。杀掉重开，五条都在，筛选后读书为两条。
- iPhone 导出 → 空白 Mac 导入，核对 ID、原文、时区和条数；重复导入不翻倍；损坏文件不污染已有数据。两台设备分别修改同一条后再导入，不丢任一方内容。
- 本地周日临近午夜补记、切换系统时区后，事件仍归原来的日；编辑和删除后周回顾更新。
- iPhone 大字号和 VoiceOver 可完成新增；Mac 只用键盘即可新增、筛选和编辑；只凭文字也能区分四类。
- 若上线 iCloud：同账号两台真机测试离线新增、并发编辑、删除后重连、退出 iCloud 和换账号；未登录不能阻塞本地记录。不得以「上传成功」代替跨设备验证，Apple 不保证即时同步。

## 调研依据

- [Apple Food Truck 官方示例](https://github.com/apple/sample-food-truck)：同一 SwiftUI target 支持 iPhone、iPad 和 Mac，展示分栏和栈式导航的组合。用于论证工程形态，而不是直接复制示例。
- [Apple：Configuring a multiplatform app target](https://developer.apple.com/documentation/xcode/configuring-a-multiplatform-app-target)：多平台 target 配置入口。
- [Apple：Syncing model data across a person’s devices](https://developer.apple.com/documentation/swiftdata/syncing-model-data-across-a-persons-devices)：CloudKit 容器、远程通知、模型兼容性和非即时同步。后续计划同步时，不依赖 `@Attribute(.unique)` 做跨设备去重。
- [Flutter 支持平台](https://docs.flutter.dev/reference/supported-platforms)：全端同期发布时值得重选技术路线的原因。
- [jrnl](https://github.com/jrnl-org/jrnl)：开源本地日记实例，可借鉴直接写入和补记体验；不把 CLI 交互照搬到手机。
- [GRDB.swift](https://github.com/groue/GRDB.swift)：若未来需要显式控制 SQLite，可评估的 Swift 替代实现。
