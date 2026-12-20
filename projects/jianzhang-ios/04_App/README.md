# 简账 v1.1（Build 8）｜公开工程

在 Xcode 打开 `JianZhang.xcodeproj`，选择 `JianZhang` scheme 和 iPhone 17 模拟器，按 `⌘R` 运行。账单、统计和数据/设置三个页面由该工程提供。`LedgerCore` 是工程内的 Swift 包，包含 SQLite、金额与日期规则、统计和文件格式。

真机运行时，在 Xcode 的 `JianZhang` target 中打开 `Signing & Capabilities`，从 `Team` 选择自己的开发团队，并将公开工程的示例 Bundle Identifier（`com.example.jianzhang`）替换为你自己的唯一标识。将 iPhone 作为运行目标，按 `⌘R`。后续覆盖安装使用同一 Bundle Identifier 和开发团队。数据/设置页可以将 JSON 备份保存到「文件」，以便在更换安装时恢复账本。

从工程目录运行账本自动化测试。

```sh
swift test --package-path LedgerCore
```

从 Xcode 选择 iPhone 17 模拟器后按 `⌘U` 运行界面测试。记账和滚动测试使用独立的虚构账本。测试计划和执行记录位于 [05_Test](../05_Test)。

公开版业务实现与 Build 8 一致，签名及 Bundle Identifier 已替换为示例配置；个人使用版的第三方图标及其资源未纳入公开工程。模拟器运行不要求自定义 App 图标。
