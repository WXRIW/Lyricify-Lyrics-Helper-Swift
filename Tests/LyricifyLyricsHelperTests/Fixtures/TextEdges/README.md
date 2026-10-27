# 文本和 JSON 解析器边界参考结果

这 139 份自编输入由未修改的 C# Helper 提交 `3fc579b029c24a1f54ebb2fd002ee3624c85c7e7` 产生 234 项观察结果，不含原歌曲歌词、凭据或实时服务响应。`Inputs/` 保留精确的 UTF-8 字节，包括 CR、LF、控制字符和末尾空白。

观察程序将全部 113 个原 C# 产品文件直接编译为仅供测试的 .NET 8 可执行程序，不修改源码并拒绝 HTTP。`provenance.json` 记录源码、观察程序和输出的哈希。精简 DTO 记录具体行类型、保存的时标、元数据、作者、背景、翻译和音节；对于上游空音节行可能抛错的时长及其他派生属性，它不会求值。

覆盖范围包括 LRC 的 UTF-16 状态机和 EOF 行为、偏移头、有符号及溢出时间、各格式 CR/LF 规则、内联及重复元数据、KRC 畸形语言数据和分隔符、YRC 作者信息及标点，以及 Spotify/Musixmatch 的 null、缺失值、标量、大小写和宽松 JSON 输入。

`TextEdgeParityTests` 检查记录的值／错误结果。以下四个案例在参考结果中保持不变，并有单独的显式 Swift 测试：

- `spotify-missing-words` 和 `spotify-null-words`：C# 可以构造文本为 null 的行。Swift 模型的文本不可为 nil，因此解析抛出 `LyricsDecodingError.invalidFormat`，而不是凭空填入空字符串。
- `musix-rich-missing-char`：缺失逐字文本时同样拒绝。
- `lys-implicit-bg-eof`：C# 检查隐式背景时访问了最后一行之外；Swift 使用安全数组边界保留该背景。

在包目录中运行：

```sh
python3 Scripts/text_reference.py check
python3 Scripts/text_reference.py verify --upstream /path/to/pinned/upstream
```

`check` 不需要 .NET 或网络。`verify` 构建观察程序并比较新导出的 C# 结果，不更改已提交的预期值；NuGet 依赖须已缓存或可以恢复。传入 `--dotnet` 可选择特定可执行程序。`generate` 会显式替换预期值和来源记录；`Tests/ReferenceTools/TextEdges/seed.py` 仅重新创建输入文件和清单。
