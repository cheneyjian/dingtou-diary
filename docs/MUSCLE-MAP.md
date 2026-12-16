# Muscle Map · SwiftUI 参考复刻

**入口**：运行 `apps/apple/DingtouDiary.xcodeproj` 的 `Diary` scheme，在日记首页点「健身」→「肌肉图谱」。关闭图谱后回到同一条健身记录的编辑页。演示数据固定在 2026 年 3 月 22–28 日；不读写个人日记，也不推断真实训练强度。

![iPhone 16e 模拟器：复核后的默认训练日与腹肌详情](images/muscle-map-reviewed.jpg)

## 本地 REA 复核

使用本机 `morluto/rea` 7.0.0（`e1606c3`）的签名与 PNG 检查函数核对了 MP4 的 `ftyp/isom` 标记，以及 9 张抽帧的 720×736 尺寸。REA 不负责解码视频；以下对比调用其 `src/domain/pngVisualDiff.ts` 的 `comparePngScreenshots`。

同取腹肌详情标题栏右侧空白处：1.6 秒参考帧取 `(472,458)–(488,474)`；新旧 1170×2532 模拟器截图均取 `(923,1425)–(949,1451)`，右下坐标不含。截图区域用 BOX 缩至 16×16；参考帧无色彩标记，按 sRGB 处理。调整白色叠层与材质的前后顺序后，REA 报告的 RGBA 平均绝对通道差从 **8.38 降至 1.22**（0–255），最大通道差从 18 降至 10。这仅衡量该区域，不是整卡或动画的相似度。另将图例和人体填色统一为同一组从原片采样的五档颜色。

[改动前截图](images/muscle-map-demo.jpg) · [改动后截图](images/muscle-map-reviewed.jpg)。改动后的完整测试结果（iPhone 16e，iOS 26.3.1）：13/13 通过，包含图谱坐标点选及返回编辑器保留草稿。

## 从视频到组件

对照[六帧图](https://kitesmotion.com/frames/muscle-map-you-can-tap-into-451701.jpg)、[参考页](https://kitesmotion.com/a/muscle-map-you-can-tap-into-451701)及本地 MP4（720×736，60 fps，约 24 秒）。本机没有 REA CLI；分析依据是 FFmpeg 抽帧、轮廓与颜色采样。未把视频打包进应用。

| 参考状态 | 测量与实现 |
| --- | --- |
| 0 s，Thu 26 | 标题在卡外。白卡约 535×564，圆角 44；日历 282×112；双人体用接近正方形的 292×298 视口。小屏为提高可读性，日历与文字不会同比缩至原片比例。 |
| 1.6 s，Abs | 日历固定，性别控件消失；人体向上放大，其他肌群降至约 20% 不透明度。两条训练记录使卡内面板比单条时高约 42 像素。 |
| 6.6 s，Forearms | 左右前臂与手同时高亮，详情列出 Reverse Barbell Curls。点击其他肌群直接切换，点击空白关闭。 |
| 13.7 s，Week / Side Delts | Week 是周汇总，不是装饰。五档从灰、黄、嫩绿到深绿；图例、详情和辅助功能都区分无训练与低负荷。 |
| 20.8 s，休息日 | 未训练分区也可查看，显示无记录提示和建议，而非虚构组数。 |

## 复用与验收

`MuscleMapCard(selection: $selection)` 是卡片入口；宿主持有 `@State private var selection = MuscleMapSelection()` 并指定宽高。`MuscleFigures` 负责路径、命中及分区动画；`MuscleWeek` 提供只读样例。`MuscleMapDemo` 只负责演示外框、设置和可取消的重播。没有新增第三方包。

- 在默认 Thu 26 点击腹肌，应看到 Cable Crunches、Hanging Leg Raises 及建议；切换至 Week，再选侧肩，应看到 Dumbbell Lateral Raises。
- 选择 Sun 22 或 Wed 25 后肌群应为灰色；点选应显示空记录而非上一天的训练。
- 重播中手动改变日期或体型，应立即接管，之前的重播不再覆盖选择。
- 在系统「辅助功能 → 动态效果 → 减弱动态效果」开启后检查：详情淡入淡出、不放大平移，着色无错峰；VoiceOver 可按肌群名称及负荷浏览。
- 真机性能验收：用 Instruments 的 Animation Hitches 在 60 Hz 与 ProMotion iPhone 上分别记录快速切日、连续点选、打开和关闭详情；模拟器截图和测试不能证明真机 60/120 fps。
