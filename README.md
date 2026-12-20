# Marina’s Product Lab · 个人产品实践集

一些奇思妙想，也有一些脚踏实地的产品尝试。

从真实需求出发，借助 AI 完成需求澄清、产品设计、技术实现与测试验证。这里汇集了我的数据产品、原生移动应用和 AI 产品原型实践，关注真实问题如何被定义、设计并转化为可验证的方案。

**[在线作品集](https://marina303.github.io/vibe_coding/)** · [项目索引](#项目索引)

## 项目索引

| 项目 | 产品方向 | 核心价值 | 当前阶段 |
| :--- | :--- | :--- | :--- |
| [设备月报数据看板](projects/device-monthly-report/) | 数据产品 | 统一设备指标、趋势与下钻分析 | 可交互演示 |
| [简账 JianZhang](projects/jianzhang-ios/) | 移动端产品 | 无广告、离线的个人记账和统计 | v1.1 Build 8 · 已完成模拟器回归，增量真机验收待完成 |
| [面试复盘工作台](projects/interview-review/) | AI 产品 | 帮助求职者更有针对性地回顾面试经历 | 原型阶段 · 网页截图与交互导览 |

## 01 · 设备月报数据看板

面向设备运营分析场景，将核心指标、时间趋势及平台、机型、渠道等分析视角汇聚在交互式 Web 月报中。

- 覆盖 PC、AIPC、Pad、Phone、OTT 等设备类型。
- 展示新增、活跃、留存、Top 5 系列 / 机型及渠道分布等视角。
- 采用 HTML、CSS、JavaScript 和 ECharts；展示数据非真实经营数据，仅供演示。

[项目说明](projects/device-monthly-report/README.md) · [打开演示](https://marina303.github.io/vibe_coding/projects/device-monthly-report/)

## 02 · 简账 JianZhang

一款极简 iOS 本地记账 App，提供收支明细切换、账单搜索与分类、周期统计，以及 CSV 导出和 JSON 备份恢复。使用 SwiftUI 和 SQLite，无需账号、广告或云同步。

这一项目保留了从需求澄清、PRD、交互设计到正式工程和测试验证的过程。v1.1（Build 8）在兼容历史账单与备份的基础上，新增首次提交时间与收支明细切换，优化删除交互并保留 5 秒撤销，同时迭代白底、红绿收支配色的原生界面。公开版保留最新业务实现和虚构测试截图，个人使用版定制图标暂不公开。

[项目介绍与界面截图](projects/jianzhang-ios/README.md) · [PRD](projects/jianzhang-ios/01_Product/PRD_v1.0.md) · [运行指南](projects/jianzhang-ios/04_App/README.md)

## 03 · 面试复盘工作台

围绕求职复盘场景探索 AI 辅助的反思与改进体验。现有 Web 原型包括工作台、新建复盘、分析等待、结果、历史记录及行动清单等界面。公开作品集提供脱敏截图与交互流程导览；真实 AI 分析链路尚未验收，核心方案、实现细节与原始材料暂不公开。

[在线原型导览](https://marina303.github.io/vibe_coding/projects/interview-review/) · [项目概览](projects/interview-review/README.md)

## 关于这个仓库

- 项目独立组织，按完成度展示可运行成果、产品文档和测试记录。
- 演示不包含真实个人账本、面试材料、公司内部原始数据或访问凭证。
- AI 是协作开发的工具，重点在需求定义、产品取舍、验证与迭代。

感谢 AI，让我的每个需求都有机会被放到 T0 级。
