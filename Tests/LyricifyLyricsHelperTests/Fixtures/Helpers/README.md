# Helper 转换参考结果

`expected.json` 由 `Tests/ReferenceTools/Helpers/Program.cs` 从上游提交 `3fc579b029c24a1f54ebb2fd002ee3624c85c7e7` 的未修改产品源码导出。运行器显式使用 invariant culture 并拒绝网络访问。合成输入向量与输出观察结果放在一起，使 Swift 测试能够应用相同的公开操作，而不必重复记录预期值。

覆盖范围包括模型发音的聚合、覆盖和重置，仅对主行应用偏移，nil 与零时标，字符串和 CJK 工具（含 nil、空值、空白，以及组合／分解 Unicode 的 UTF-16 序数比较），繁简字符查找表，Explicit 词转换，纯音乐检测，信息行范围，Apple Music 预处理及大小写转换，以及 YRC 和 Musixmatch 清理。

运行 `python3 Scripts/helper_reference.py check`，或运行 `python3 Scripts/helper_reference.py verify --upstream /absolute/path/to/pinned/checkout` 重新构建观察程序并比较新的 C# 输出。显式执行 `generate` 会替换预期夹具。所有操作均不会修改产品源码。

该参考结果不声称基于 ICU 的强制中文转换与上游 Windows `CHTCHSConv` 实现完全一致。Swift 值复制安全、空集合和畸形输入的安全处理在 C# API 的修改／异常行为不同时分别测试。
