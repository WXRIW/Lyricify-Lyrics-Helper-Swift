# C# 参考运行器

此测试工具观察上游提交 `3fc579b029c24a1f54ebb2fd002ee3624c85c7e7` 的未修改产品源码，不执行上游 Demo。Demo 当前会发起真实 LRCLIB 请求；解析观察模式拒绝经由 `BaseApi.HttpClient` 的所有请求；provider 观察模式以纯内存 HTTP handler 调用原版源 API，也不联系真实服务。在新机器上恢复 NuGet 依赖可能需要访问 NuGet 网络；执行构建后的夹具运行器不需要任何服务。

从 Swift 包根目录运行：

```sh
# No .NET SDK, upstream checkout or network required.
python3 Scripts/reference.py check

# Read a clean, separate checkout of the pinned C# revision.
python3 Scripts/reference.py generate --upstream /path/to/Lyricify-Lyrics-Helper
python3 Scripts/reference.py verify --upstream /path/to/Lyricify-Lyrics-Helper
python3 Scripts/reference.py verify-providers --upstream /path/to/Lyricify-Lyrics-Helper

# Optional: original demo outputs remain local and ignored.
python3 Scripts/reference.py demos --upstream /path/to/Lyricify-Lyrics-Helper
```

SDK 不在 PATH 中时使用 `--dotnet /absolute/path/to/dotnet`。需要 .NET 8 或更新版本的 SDK，以及 .NET 8 运行时／目标包。初次生成在 macOS arm64 上使用 SDK 10.0.201 和运行时 8.0.11。`provenance.json` 记录 SDK、依赖以及每个编译的上游 `.cs` 文件的 SHA-256。控制台项目以相同的 nullable/unsafe 设置直接编译原始源码，生成 `net8.0` 测试可执行程序；它不编辑上游工程、不更改实际库的目标框架，也不添加替代实现。

`generate` 校验检出的提交和干净工作区后，会替换合成预期数据、来源记录及反射 API 清单；提交前应审阅其差异。`verify` 重新运行 C# 参考程序并比较所有案例／模型观察结果；主机环境元数据可以不同，但生成字符串的换行仍有意义。`check` 验证独立夹具路径、输入字节哈希、案例 ID 和代表性语义哨兵。上述命令均不声称 Swift 移植已通过这些夹具；Swift 差异测试须随着实现可用而消费 `expected.json`。

DTO 模式为版本 1。每次操作要么返回 `status: value` 及显式可为 null 的 `value`，要么返回 `status: error`、异常完整类型和参数名称。堆栈跟踪及因环境而异的异常消息被排除。TTML 的显式诊断回调字符串会保留。模型携带具体类型名称、可为 null 的毫秒值、所有由接口派生的值、递归子行、复合音节、翻译、多语言文本数组、显式发音覆盖、隐藏的选中语言及未分配文本。语言／翻译条目使用数组，以便观察插入顺序。生成字符串保留每一个空白字符和换行。每个生成器都使用新解析的输入，避免一个生成器的修改影响另一个。

`public-api.json` 列出 333 个导出的上游类型和 2,085 个已声明公开成员，包括嵌套类型、枚举值、重载和参数默认值。它是反射清单，并不证明每个成员均已移植。旧版 Provider 外壳及会抛错的属性仍保留在清单中，须在 Swift 映射里标记为上游未实现。

`reference_seed_inputs.py` 使用合成文本重建 28 份自编的小型输入，应仅在有意编辑这些输入时运行。夹具旁的 `.gitattributes` 禁止对输入进行文本转换，包括 UTF-8 BOM、UTF-16 BOM 和 CRLF 案例。

原 Demo 歌词不会复制到公开夹具。`demos` 将完整观察结果写入被忽略的 `.work/upstream-demos/`，并将不含文本、只有哈希／数量的摘要写入 `Fixtures/Reference/upstream-demo-summary.json`。`AppleSyllableDemo.txt` 是 Apple JSON 容器：其原始统一解析器结果为 null 是正确的。另行标注的本地派生案例提取 `data[0].attributes.ttml`，用以测试实际的 69 行 TTML；它不会改变原始案例的含义。不再需要时删除 `.work`、`bin` 和 `obj`；均可通过这些工具及固定检出重新生成。

上游源码采用 Apache-2.0；复制或改编时保留本包的 LICENSE/NOTICE。缓存的 Newtonsoft.Json 13.0.3 和 SharpZipLib 1.4.2 包元数据声明为 MIT。检查过的 CHTCHSConv 1.0.0 包没有许可证声明或随附许可证，只有 Microsoft 下载链接。本运行器将其作为外部测试依赖引用，不重新分发其 DLL 或表格。在公开 Swift 产品中复用该依赖的实现／数据，需要另行记录来源决定。上游许可证不意味着有权重新分发其 Demo 中的商业歌曲歌词，因此此处仅包含合成夹具文本。

`verify-providers` 通过 `ProviderReferenceObserver.cs` 对标准源行为作离线观察，并与 `Fixtures/ProviderReference/observations.json` 比较。17 组输入全为合成文本，覆盖 QRC 裸引号／属性空白／CDATA／字符引用、QQ 主辅轨返回规则、Apple 首项和 localized 权威性；QQ 请求被内存 HTTP handler 接管，不联系真实服务。此观察器不改变任何上游产品源码，也不改变原版未支持容器的含义。
