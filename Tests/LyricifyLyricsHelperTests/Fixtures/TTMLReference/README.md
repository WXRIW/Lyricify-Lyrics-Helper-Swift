# 标准 TTML 边界参考结果

这 20 个合成文档覆盖原生发音分组、不同语言间冲突的分组、来源顺序、继承时钟、不完整时间区间、背景身份和序数关联、整个背景的回退、精确空白、XML 注释／处理指令、语言标记大小写重复、带状态的 agent 顺序、严格来源时钟、元数据属性优先级、中文替换、非 TTML 根节点、精确 Unicode 键身份、重复行键及各文本语言覆盖、翻译键和 agent 标识符。

`expected.json` 通过 `Tests/ReferenceTools/Program.cs`，由提交 `3fc579b029c24a1f54ebb2fd002ee3624c85c7e7` 的未修改 C# 产品源码生成；它绝不由 Swift 实现生成。每条记录包含输入的精确 SHA-256。测试比较默认／诊断模式、关闭发音模式、原始中文模式和 Apple Music 预处理下的全部公开模型字段，以及所有诊断消息。

运行 `python3 Scripts/ttml_reference.py check` 无需 .NET；运行 `python3 Scripts/ttml_reference.py verify --upstream /absolute/path/to/pinned/checkout` 可在临时目录重新生成并比较。`generate` 会有意替换已提交的预期结果，应仅在审查上游来源后使用。

独立的 Swift 编程测试验证 4 Mi 个 UTF-16 代码单元和深度 128 的文档限制，并在两种模式下拒绝 DTD。关闭发音的 C# 路径允许 DTD 展开；Swift 则有意在两种模式中均应用更安全的默认路径。平台 XML 解析器的错误措辞不视为可跨平台稳定的内容。
