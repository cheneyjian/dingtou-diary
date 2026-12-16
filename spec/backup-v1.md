# 定投日记 · JSON 备份 v1

UTF-8 JSON 对象：`{"schemaVersion":1,"entries":[...]}`。版本为整数。每条记录必须包含以下全部键；额外键可忽略，但记录级 `workout` 和 `reading` 分别为 [v2](backup-v2.md) 和 [v3](backup-v3.md) 保留。v1 中只要任一记录出现其中任一键（包括 `null`），必须拒绝整批，不能忽略明细后导入。`category` 的值为 `reading` 仍然合法。

|键|约束|
|---|---|
|id|小写连字符格式 UUID|
|category|`reading`、`exercise`、`investment`（投资日记）、`friends` 或 `family`|
|occurredAt, createdAt, updatedAt|UTC 公历时刻，固定格式 `YYYY-MM-DDTHH:mm:ss.SSSZ`，三位毫秒|
|timeZoneID|事件发生地 IANA 时区标识（含 `UTC`），未知时区拒绝|
|note|字符串，允许空字符串，不允许 null|
|durationMinutes|null 或正整数，最大 2147483647；缺键不等于 null|

判等比较以上字段值，不比较键顺序、JSON 缩进、记录在数组的位置。导入先校验所有输入，再和库内记录合并并以事务写入。相同 ID 相同内容跳过（文件内重复同理）；同 ID 不同内容拒绝整批，任何错误均不改变原库。未知版本拒绝。不根据备份中缺失的记录执行删除。备份明文，非同步协议。按发生地自然日分组，周一为一周起点，以设备当前日期所在周为本周。
