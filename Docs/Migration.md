# Swift 迁移说明

本文集中记录相对原版 C# 歌词库的 Swift API、iOS 接入、第三方归属、兼容性、源码映射和历史验证。日常使用可先阅读 [文档目录](README.md) 与项目首页。历史测试结果只适用于当时的源码和环境。

## API 与格式约定

Swift 名称采用 lowerCamelCase 方法、值模型和 async/throws。C# 的命名空间对应目录；`Line`／`Syllable` 枚举替代继承分派，`Provider`／`Searcher` 是协议，Web 客户端是 actor。完整落点见 [上游源码映射](#上游源码与-swift-实际落点)，原始公开成员清单见测试夹具 `Reference/public-api.json`。

### 模型与解析

| C# 能力 | Swift 入口 |
| --- | --- |
| ParseHelper.ParseLyrics | `try ParseHelper.parseLyrics(_:rawType:)`，省略 rawType 则检测 |
| TypeHelper / LyricsTypeDetector | `TypeHelper.getLyricsTypes`、`getLyricsType`、`tryParseRawType`、`getDisplayName`、`isLyricsType` |
| FileInfo / AdditionalFileInfo | `LyricsFileInfo`、`AdditionalFileInfo.general/krc/spotify` |
| ILineInfo / 四种具体行 | `ILineInfo`、`Line.line/syllable/fullLine/fullSyllable` |
| ISyllableInfo / 单个及复合项 | `ISyllableInfo`、`Syllable.syllable/full`、`FullSyllableInfo.subItems` |
| ITrackMetadata / 歌曲数据 | `TrackMetadata`、`TrackMultiArtistMetadata`、`SpotifyTrackMetadata` |

LRC offset 由标准解析器按原版状态机消费，调用方不能再叠加一次文件偏移。

canonical 时间为整数毫秒；可缺失时间为 `Int?`，0 是有效值。`Pronunciations` 保持语言首次插入顺序并按大小写不敏感查找。翻译字典不约定序列化顺序。Swift Codable 是本包结构，不能直接当作 Newtonsoft 的 JSON wire schema。

`Line.isSyllable` 判断枚举是否为逐字行类型，即使该类型的音节数组为空也为 true；具体 `SyllableLineInfo.isSyllable` 判断数组是否非空。

普通 `Line.text` 整体替换会降为普通行；需要逐字变换请使用 `mapText`，以免无意丢失组和发音。值类型复制不共享可变子项。原 C# 部分派生值有缓存，Swift 即时计算；空复合组使用空文本／0 边界，不触发下标崩溃。

`TtmlParser.parse` 默认开启简体替换与发音；两者可以分别关闭，并可传 `diagnostic` 回调。非法／超限 TTML 返回空模型；多数其他 parser 对无效数值或结构抛 `LyricsDecodingError`。默认入口对 unknown 与三个上游未接入容器返回 `nil`。

### 上游对齐与应用投影

标准接口和行为以固定 C# 提交 `3fc579b029c24a1f54ebb2fd002ee3624c85c7e7` 为依据；应用显示、导入与选用策略由 Core 适配，平台差异单独记录并回归。原版 `ParseHelper` 只收歌词字符串，文件字节解码属于应用导入边界。

QQ 标准 API 按 `GetLyricsAsync`：各轨解密失败跳过，只有十六进制格式错误且识别为 LRC 时使用明文；解密文本包含 `<?xml` 才读 `Lyric_1`，此时 XML 错误传播；标准返回仅采用原文与译文决定可用性。Swift response 保留原始 XML 等既有平台字段，但不将 App 发音轨恢复或主轨验证策略冒充原版返回契约。

Apple 标准归一化按 `LyricResponse.NormalizeTtml`：只读第一个 song 的第一个 `syllable-lyrics` 记录，非空 `ttmlLocalizations` 权威，否则取 `ttml`；候选必须同时含字面 `begin=` 和 `end=`。不扫描后续项／`lyrics` 关系／直接记录／根字段；App 的可用性选择与 Atmos 元数据从 raw 容器在 Core 处理。

`QrcXMLUtils` 保留原版引号、裸 `&` 和字符引用规则。Foundation 属性换行的等价适配跳过 CDATA；这与 App 对合法 XML 的来源保真读取分开，不能以 App 预期覆盖 C# 输出。输入大小与 DTD／外部实体拒绝仍是明确的平台安全差异。

`Fixtures/ProviderReference/observations.json` 的 17 组值由未修改的 C# `XmlUtils`、QQ API 和 Apple `NormalizeTtml` 实际运行生成。通过 `python3 Scripts/reference.py verify-providers --upstream /clean/pinned/checkout` 可重跑比较，不能用 Swift 输出更新预期。既有 `verify` 继续验证 28 组解析、模型与生成器观察。

### 生成与处理

`GenerateHelper.generateString(_:lyricsType:newline:)` 返回可用字符串，空或不支持的目标返回 `nil`。具体生成器保留格式特有选项，默认 LF；需要另一环境换行时显式传 `newline`。

| 格式 | 可表达 | 转换时可能丢失 |
| --- | --- | --- |
| LRC | 行起点，可选输出终点空行，子行合并或分行 | 音节、原始子行关系、对齐、多语言发音 |
| LYL | 行起止与文本 | 逐字时标、背景身份、对齐、多语言发音 |
| LYS | 音节时标、对齐、主／背景标记 | 多个背景组和多语言来源侧轨 |
| QRC | 音节时标，子行另起一行 | 对齐、原始背景关系、发音／翻译侧轨 |
| KRC | 相对行起点的音节时标 | 完整多语言来源、背景身份、对齐 |
| YRC | 音节起点与时长 | 完整多语言来源、背景身份、对齐 |

生成器与上游一样不是完整来源档案导出器；需要无损保存请保存原始输入。OffsetHelper 正值减时间，默认不递归 subLine；`offsetting(_:by:)` 同样只变换主行。

处理入口包括 `AppleMusic`、`Yrc`、`Musixmatch`、`Explicit`、`InfoLines`、`SyncDowngrade`、`SyllableWordMerger`，以及 `PronunciationHelper`、`InstrumentalHelper`、`StringHelper`、`ChineseHelper`、`MathHelper`。`ChineseHelper` 默认 `toSC`／`toTC` 使用上游字符表；`s2t`／`t2s` 与 `force: true` 使用 Apple ICU 代替原 CHTCHSConv，字词转换不承诺全量一致。原版的全局处理策略没有自动附加到 parse；需要时由调用方显式执行。

### 解密

`QrcDecrypter.decryptLyrics` 接受十六进制字符串或字节，`KrcDecrypter.decryptLyrics` 接受 Base64 字符串或字节。`QrcHelper`、`KrcHelper` 以注入客户端获取并解密；QQ `mid` 入口先查询数字 ID。`QrcXMLUtils` 只对 QQ 旧格式做修复，不作为任意 TTML 的容错规则。

`DESHelper` 提供 `keySchedule`／`crypt` 和 `tripleDESKeySetup`／`tripleDESCrypt`，支持 `.encrypt`／`.decrypt`，分别使用 8／24 字节密钥、16×6／3×16×6 的轮密钥数组。每次只处理一个不填充的 8 字节块；无效模式或数组尺寸在调用前抛错。

`LyricsCrypto` 提供协议需要的 MD5、AES、3DES、inflate 和 hex 编解码。MD5 用于与上游协议／缓存键兼容，不是新的安全设计。解压有大小上限，密钥／IV 长度先校验再调用系统加密接口。QRC 使用其特有 DES 变种，不能替换成系统标准 3DES。

### 网络配置

所有 API 接受 `HTTPTransport`；`URLSessionTransport(session:)` 可复用调用方会话，也可传 URLSessionConfiguration 配置代理／超时。默认创建无 Cookie 持久化的 ephemeral 会话。没有进程级共享 HTTPClient 或代理修改。`ProviderHelper` 提供显式拥有的八客户端注册器，其 `searchers` 复用相同实例。

| API | 主要入口与配置 |
| --- | --- |
| QQMusicAPI | search／searchAlternative、两种 mobile search、专辑／歌手／榜单／歌单／歌曲／链接、getLyric、getLyricsRaw／getLyrics；cookie setter |
| NeteaseAPI | search／searchNew、getDatum／getSongs／getAlbum／getPlaylist、getLyric／getLyricNew；EAPI／WEAPI 与 cookie。searchNew 保留 `ar`／`al`／`dt`／`alia`，并为不存在的标准字段添加 `artists`／`album`／`duration`／`alias` 别名 |
| KugouAPI | getSearchSong、getSearchLyrics、download、getEncryptedLyrics／getLyrics |
| SodaMusicAPI | search、getDetail；注入设备标识／时钟 |
| LRCLIBAPI | search、get、getByID；baseURL 可注入 |
| AppleMusicAPI | access/media-user token setter、storefront、search、getLyrics／getLyricsContainer／getTTML；locale 参数；地区回退与 bearer 重试沿用原版 |
| MusixmatchAPI | MusixmatchOptions、token、track 搜索／解析、full lyrics、translations；request hook、注入发送／等待、间隔与重试 |
| SpotifyAPI | sp_dc／access token、search／searchTrackCandidates、getLyrics；服务端时间与 TOTP、显式 cookie fallback |

`JSONValue` 保留对象、数组、null、整数／无符号整数／Decimal 与文本；下标缺失返回 `.null`，使用 `contains` 区分字段缺失和显式 null。原 C# 大量 Response 类通过此原始响应模型提供相同字段能力，另有歌词／候选便利结构，不生成数百个只存字段的类型。

Web API 使用 `async throws`。HTTP／服务状态与配置检查使用 `WebAPIError`；底层传输错误和 JSON 解码错误也可能直接抛出。取消不包装成网络错误。例如 LRCLIB 的请求或解析失败在 Swift 中抛错，原版对应入口会返回 null；迁移调用方须显式处理错误，不能把两者当作相同的失败契约。API setter 变更凭据会失效旧世代 token 刷新与响应。认证页面解析与 fallback 均为固定上游协议的适配，不访问用户浏览器、不自动获取外部账号。

### 搜索

八个 `*Searcher` 实现 `Searcher`，结果实现 `SearchResult` 并保留源 ID、raw、matchType 与所属客户端。`SearcherHelper`／`SearchersHelper` 创建或获取实例；`SearchHelper.search` 是便利入口。上游 match categories、权重、艺人别名和两轮查询扩展保留；同分候选稳定按来源顺序返回，取消会传播。App 通过 `CompareHelper.compareTrack` 获取匹配等级，再自行应用匹配门槛及候选排序策略。

上游 `IProvider` 本身为空、`Provider` 为抽象类型，三个 `*ProviderResult` getter 仍抛 NotImplemented。Swift 仅提供对应协议契约，不导出伪完成的占位结果实现。实际功能通过 Web API 和 Searcher 提供。

---

## 解析范围与应用接入

本包只维护与固定 C# 参考对应的歌词解析器和模型。`ParseHelper.parseLyrics` 是统一入口；各格式解析器可单独调用。没有第二套来源解析器、来源快照或来源模型。

标准模型使用整数毫秒、单个 `subLine`、原版的多语言 `Pronunciations` 和翻译字典。发音关联、回退选择、中文替换、背景译文过滤及文件偏移均由标准解析器处理。模型不保存独立发音时标或多背景分组；需要完整输入时由调用方保存原文，不通过另一套解析结果替代标准行为。

与 .NET 的 XML 对象对应的 `LyricsXMLNode`／`LyricsXMLTree` 用于格式检测及 QRC XML Helper，它们不输出另一套歌词模型。`LyricsDecodingError`、HTTPTransport、JSONValue 和系统加密实现属于 Swift 平台适配。

Lyricify for iOS 通过平级本地 Package 依赖本包。Core 直接使用既有应用模型，维护独立发音时标、来源空白、多背景分组、来源行序和导入兼容等显示投影；它们不再由 Helper 导出，也不能作为标准解析的兼容性结果。LRC 的状态与偏移仍由原版解析器计算，Core 只保存来源行身份与播放坐标；YRC 标准化使用原版毫秒模型的优化器。

应用负责容器外壳、辅助歌词合并、显示分词、规范化、作者与首尾策略、Atmos、私有服务、缓存和账号状态。Apple 的严格账号地区校验与扩大的 403 刷新、Musixmatch 的受限重试留在 Core 客户端，Helper 不再提供这些应用策略模式。未被应用使用的 Spotify OAuth 回调扩展已移除。不要为了应用需要向 Helper 再添加一套格式解析路径。

## 来源及第三方归属

参考版本为 C# Helper `3fc579b029c24a1f54ebb2fd002ee3624c85c7e7`，Copyright 2023 XY Wang, WXRIW，Apache-2.0。LICENSE、NOTICE 和上游致谢原文保留。

QRCModifiedDES.swift 对应原版专有的 DES S-box、字节顺序和密钥调度，不能替换成标准 DES。字符表、信息行关键词和艺人别名表来自原版对应源码。

运行时使用 Apple Foundation、Foundation XML、CommonCrypto、CryptoKit 和 zlib；不分发系统实现或 ICU 数据库。可选 C# 参考工具使用 Newtonsoft.Json、SharpZipLib 和 CHTCHSConv；这些仅供测试的包不进入 Swift 产品。

上游致谢 LyricParser（MIT）与 163MusicLyrics（Apache-2.0），许可原文位于 NOTICE。本包不包含真实账号数据或上游 Demo 歌词。

## 兼容性与验证

固定 C# 参考结果保存在 `Tests/LyricifyLyricsHelperTests/Fixtures`，不由 Swift 输出重新生成。`ReferenceParityTests`、`TtmlEdgeParityTests`、`TextEdgeParityTests`、`HelperTransformationTests` 和 `SearcherParityTests` 对照原版行为；加密及 HTTP 测试使用合成向量和模拟传输。

Swift 采用值类型、async throws、actor 和系统 XML／加密接口，序列化格式不是 Newtonsoft JSON 的逐字节替代。保留有界输入解码和 DTD／外部实体拒绝；不复现无界内存分配或非法数组访问。

TTML 使用精确 UTF-16 键身份、原版发音选择与分组规则。没有背景原文时，括号内的背景译文从主译文剥离并丢弃；有子行时才附加到子行。

```sh
swift test
python3 Scripts/reference.py check
python3 Scripts/ttml_reference.py check
python3 Scripts/helper_reference.py check
python3 Scripts/text_reference.py check
```

编译、离线夹具和模拟 HTTP 测试不能证明真实服务、账号、真机动画或分发审核状态。

## 上游源码与 Swift 实际落点

基准：`3fc579b029c24a1f54ebb2fd002ee3624c85c7e7`。以下覆盖全部113个产品C#文件；目录分层保持，相关小类型合并到同一Swift文件。表格表示实现位置，测试覆盖及明确差异见 本迁移文档的兼容性章节，不等于每个反射成员逐一复制。

| 上游文件 | Swift 源文件 | 适配说明 |
| --- | --- | --- |
| `Decrypter/Krc/Decrypter.cs` | [Decrypter/Decrypters.swift](../Sources/LyricifyLyricsHelper/Decrypter/Decrypters.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Decrypter/Krc/Helper.cs` | [Decrypter/Decrypters.swift](../Sources/LyricifyLyricsHelper/Decrypter/Decrypters.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Decrypter/Krc/Model.cs` | [Providers/Web/JSONValue.swift](../Sources/LyricifyLyricsHelper/Providers/Web/JSONValue.swift)、[Parsers/TextParsers.swift](../Sources/LyricifyLyricsHelper/Parsers/TextParsers.swift) | Kugou 下载响应保留为 JSONValue；KRC 翻译数据由解析器消费，没有逐一镜像原 wire DTO 类。 |
| `Decrypter/Qrc/DESHelper.cs` | [Decrypter/DESHelper.swift](../Sources/LyricifyLyricsHelper/Decrypter/DESHelper.swift)、[Decrypter/QRCModifiedDES.swift](../Sources/LyricifyLyricsHelper/Decrypter/QRCModifiedDES.swift) | 公开单块 Crypt／KeySchedule 与 TripleDESCrypt／TripleDESKeySetup 的 Swift 等价入口；协议变种及两种模式以固定 C# 向量验证。 |
| `Decrypter/Qrc/Decrypter.cs` | [Decrypter/Decrypters.swift](../Sources/LyricifyLyricsHelper/Decrypter/Decrypters.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Decrypter/Qrc/Helper.cs` | [Decrypter/Decrypters.swift](../Sources/LyricifyLyricsHelper/Decrypter/Decrypters.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Decrypter/Qrc/Model.cs` | [Providers/Web/QQMusic/QQMusicAPI.swift](../Sources/LyricifyLyricsHelper/Providers/Web/QQMusic/QQMusicAPI.swift)、[Providers/Web/JSONValue.swift](../Sources/LyricifyLyricsHelper/Providers/Web/JSONValue.swift) | QQMusicLyricsResponse 提供歌词／翻译／发音及 rawXML；歌曲容器保留为 JSONValue。 |
| `Decrypter/Qrc/XmlUtils.cs` | [Decrypter/QrcXMLUtils.swift](../Sources/LyricifyLyricsHelper/Decrypter/QrcXMLUtils.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Generators/KrcGenerator.cs` | [Generators/SyllableGenerators.swift](../Sources/LyricifyLyricsHelper/Generators/SyllableGenerators.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Generators/LrcGenerator.cs` | [Generators/LrcGenerator.swift](../Sources/LyricifyLyricsHelper/Generators/LrcGenerator.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Generators/LyricifyLinesGenerator.cs` | [Generators/LyricifyLinesGenerator.swift](../Sources/LyricifyLyricsHelper/Generators/LyricifyLinesGenerator.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Generators/LyricifySyllableGenerator.cs` | [Generators/SyllableGenerators.swift](../Sources/LyricifyLyricsHelper/Generators/SyllableGenerators.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Generators/QrcGenerator.cs` | [Generators/SyllableGenerators.swift](../Sources/LyricifyLyricsHelper/Generators/SyllableGenerators.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Generators/YrcGenerator.cs` | [Generators/SyllableGenerators.swift](../Sources/LyricifyLyricsHelper/Generators/SyllableGenerators.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Helpers/General/ChineseHelper.cs` | [Helpers/General/ChineseHelper.swift](../Sources/LyricifyLyricsHelper/Helpers/General/ChineseHelper.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Helpers/General/MathHelper.cs` | [Helpers/General/MathHelper.swift](../Sources/LyricifyLyricsHelper/Helpers/General/MathHelper.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Helpers/General/StringHelper.cs` | [Helpers/General/StringHelper.swift](../Sources/LyricifyLyricsHelper/Helpers/General/StringHelper.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Helpers/GeneratorHelper.cs` | [Helpers/GenerateHelper.swift](../Sources/LyricifyLyricsHelper/Helpers/GenerateHelper.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Helpers/InstrumentalHelper.cs` | [Helpers/InstrumentalHelper.swift](../Sources/LyricifyLyricsHelper/Helpers/InstrumentalHelper.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Helpers/OffsetHelper.cs` | [Helpers/OffsetHelper.swift](../Sources/LyricifyLyricsHelper/Helpers/OffsetHelper.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Helpers/Optimization/AppleMusic.cs` | [Helpers/Optimization/AppleMusic.swift](../Sources/LyricifyLyricsHelper/Helpers/Optimization/AppleMusic.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Helpers/Optimization/Explicit.cs` | [Helpers/Optimization/Explicit.swift](../Sources/LyricifyLyricsHelper/Helpers/Optimization/Explicit.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Helpers/Optimization/InfoLines.cs` | [Helpers/Optimization/InfoLines.swift](../Sources/LyricifyLyricsHelper/Helpers/Optimization/InfoLines.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Helpers/Optimization/Musixmatch.cs` | [Helpers/Optimization/Musixmatch.swift](../Sources/LyricifyLyricsHelper/Helpers/Optimization/Musixmatch.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Helpers/Optimization/SyllableWordMerger.cs` | [Helpers/Optimization/SyllableWordMerger.swift](../Sources/LyricifyLyricsHelper/Helpers/Optimization/SyllableWordMerger.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Helpers/Optimization/SyncDowngrade.cs` | [Helpers/Optimization/SyncDowngrade.swift](../Sources/LyricifyLyricsHelper/Helpers/Optimization/SyncDowngrade.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Helpers/Optimization/Yrc.cs` | [Helpers/Optimization/Yrc.swift](../Sources/LyricifyLyricsHelper/Helpers/Optimization/Yrc.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Helpers/ParseHelper.cs` | [Helpers/ParseHelper.swift](../Sources/LyricifyLyricsHelper/Helpers/ParseHelper.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Helpers/PronunciationHelper.cs` | [Helpers/PronunciationHelper.swift](../Sources/LyricifyLyricsHelper/Helpers/PronunciationHelper.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Helpers/ProviderHelper.cs` | [Helpers/ProviderHelper.swift](../Sources/LyricifyLyricsHelper/Helpers/ProviderHelper.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Helpers/SearchHelper.cs` | [Searchers/SearcherHelper.swift](../Sources/LyricifyLyricsHelper/Searchers/SearcherHelper.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Helpers/TypeHelper.cs` | [Helpers/TypeHelper.swift](../Sources/LyricifyLyricsHelper/Helpers/TypeHelper.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Helpers/Types/LyricsTypeDetector.cs` | [Helpers/TypeHelper.swift](../Sources/LyricifyLyricsHelper/Helpers/TypeHelper.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Helpers/Types/LyricsTypes.cs` | [Helpers/TypeHelper.swift](../Sources/LyricifyLyricsHelper/Helpers/TypeHelper.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Models/AdditionalFileInfo.cs` | [Models/LyricsData.swift](../Sources/LyricifyLyricsHelper/Models/LyricsData.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Models/FileInfo.cs` | [Models/LyricsData.swift](../Sources/LyricifyLyricsHelper/Models/LyricsData.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Models/ILineInfo.cs` | [Models/LineInfo.swift](../Sources/LyricifyLyricsHelper/Models/LineInfo.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Models/ISyllableInfo.cs` | [Models/SyllableInfo.swift](../Sources/LyricifyLyricsHelper/Models/SyllableInfo.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Models/ITrackMetadata.cs` | [Models/LyricsData.swift](../Sources/LyricifyLyricsHelper/Models/LyricsData.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Models/LineInfo.cs` | [Models/LineInfo.swift](../Sources/LyricifyLyricsHelper/Models/LineInfo.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Models/LyricsData.cs` | [Models/LyricsData.swift](../Sources/LyricifyLyricsHelper/Models/LyricsData.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Models/LyricsTypes.cs` | [Models/LyricsData.swift](../Sources/LyricifyLyricsHelper/Models/LyricsData.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Models/SyllableInfo.cs` | [Models/SyllableInfo.swift](../Sources/LyricifyLyricsHelper/Models/SyllableInfo.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Models/SyncTypes.cs` | [Models/LyricsData.swift](../Sources/LyricifyLyricsHelper/Models/LyricsData.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Models/TrackMetadata.cs` | [Models/LyricsData.swift](../Sources/LyricifyLyricsHelper/Models/LyricsData.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Parsers/AttributesHelper.cs` | [Parsers/TextParsers.swift](../Sources/LyricifyLyricsHelper/Parsers/TextParsers.swift) | 上游 internal；由 ParseUtilities 实现。 |
| `Parsers/KrcParser.cs` | [Parsers/TextParsers.swift](../Sources/LyricifyLyricsHelper/Parsers/TextParsers.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Parsers/LrcParser.cs` | [Parsers/TextParsers.swift](../Sources/LyricifyLyricsHelper/Parsers/TextParsers.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Parsers/LyricifyLinesParser.cs` | [Parsers/TextParsers.swift](../Sources/LyricifyLyricsHelper/Parsers/TextParsers.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Parsers/LyricifySyllableParser.cs` | [Parsers/TextParsers.swift](../Sources/LyricifyLyricsHelper/Parsers/TextParsers.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Parsers/Models/Musixmatch.cs` | [Parsers/JSONParsers.swift](../Sources/LyricifyLyricsHelper/Parsers/JSONParsers.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Parsers/Models/Spotify.cs` | [Parsers/JSONParsers.swift](../Sources/LyricifyLyricsHelper/Parsers/JSONParsers.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Parsers/Models/Yrc.cs` | [Parsers/TextParsers.swift](../Sources/LyricifyLyricsHelper/Parsers/TextParsers.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Parsers/MusixmatchParser.cs` | [Parsers/JSONParsers.swift](../Sources/LyricifyLyricsHelper/Parsers/JSONParsers.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Parsers/QrcParser.cs` | [Parsers/TextParsers.swift](../Sources/LyricifyLyricsHelper/Parsers/TextParsers.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Parsers/SpotifyParser.cs` | [Parsers/JSONParsers.swift](../Sources/LyricifyLyricsHelper/Parsers/JSONParsers.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Parsers/TtmlParser.Pronunciation.cs` | [Parsers/TtmlParserPronunciation.swift](../Sources/LyricifyLyricsHelper/Parsers/TtmlParserPronunciation.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Parsers/TtmlParser.cs` | [Parsers/TtmlParser.swift](../Sources/LyricifyLyricsHelper/Parsers/TtmlParser.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Parsers/YrcParser.cs` | [Parsers/TextParsers.swift](../Sources/LyricifyLyricsHelper/Parsers/TextParsers.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Providers/IProvider.cs` | [Providers/Provider.swift](../Sources/LyricifyLyricsHelper/Providers/Provider.swift) | 空接口／抽象基类／结果接口转为 Swift 协议。 |
| `Providers/IProviderResult.cs` | [Providers/Provider.swift](../Sources/LyricifyLyricsHelper/Providers/Provider.swift) | 空接口／抽象基类／结果接口转为 Swift 协议。 |
| `Providers/KugouProviderResult.cs` | [Providers/Provider.swift](../Sources/LyricifyLyricsHelper/Providers/Provider.swift) | 上游 getter 均 NotImplemented；仅保留协议契约，无占位结果类。 |
| `Providers/NeteaseProviderResult.cs` | [Providers/Provider.swift](../Sources/LyricifyLyricsHelper/Providers/Provider.swift) | 上游 getter 均 NotImplemented；仅保留协议契约，无占位结果类。 |
| `Providers/Provider.cs` | [Providers/Provider.swift](../Sources/LyricifyLyricsHelper/Providers/Provider.swift) | 空接口／抽象基类／结果接口转为 Swift 协议。 |
| `Providers/QQMusicProviderResult.cs` | [Providers/Provider.swift](../Sources/LyricifyLyricsHelper/Providers/Provider.swift) | 上游 getter 均 NotImplemented；仅保留协议契约，无占位结果类。 |
| `Providers/Web/AppleMusic/Api.cs` | [Providers/Web/AppleMusic/AppleMusicAPI.swift](../Sources/LyricifyLyricsHelper/Providers/Web/AppleMusic/AppleMusicAPI.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Providers/Web/AppleMusic/Response.cs` | [Providers/Web/JSONValue.swift](../Sources/LyricifyLyricsHelper/Providers/Web/JSONValue.swift) | 保留字段的 JSONValue 响应，非逐一镜像 C# wire DTO 类。 |
| `Providers/Web/BaseApi.cs` | [Providers/Web/HTTPTransport.swift](../Sources/LyricifyLyricsHelper/Providers/Web/HTTPTransport.swift) | 显式实例／传输注入代替全局客户端与全局代理。 |
| `Providers/Web/Kugou/Api.cs` | [Providers/Web/Kugou/KugouAPI.swift](../Sources/LyricifyLyricsHelper/Providers/Web/Kugou/KugouAPI.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Providers/Web/Kugou/Response.cs` | [Providers/Web/JSONValue.swift](../Sources/LyricifyLyricsHelper/Providers/Web/JSONValue.swift) | 保留字段的 JSONValue 响应，非逐一镜像 C# wire DTO 类。 |
| `Providers/Web/LRCLIB/Api.cs` | [Providers/Web/LRCLIB/LRCLIBAPI.swift](../Sources/LyricifyLyricsHelper/Providers/Web/LRCLIB/LRCLIBAPI.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Providers/Web/LRCLIB/Response.cs` | [Providers/Web/JSONValue.swift](../Sources/LyricifyLyricsHelper/Providers/Web/JSONValue.swift) | 保留字段的 JSONValue 响应，非逐一镜像 C# wire DTO 类。 |
| `Providers/Web/MusixMatch/Api.cs` | [Providers/Web/MusixMatch/MusixmatchAPI.swift](../Sources/LyricifyLyricsHelper/Providers/Web/MusixMatch/MusixmatchAPI.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Providers/Web/MusixMatch/ApiOptions.cs` | [Providers/Web/MusixMatch/MusixmatchAPI.swift](../Sources/LyricifyLyricsHelper/Providers/Web/MusixMatch/MusixmatchAPI.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Providers/Web/MusixMatch/Response.cs` | [Providers/Web/JSONValue.swift](../Sources/LyricifyLyricsHelper/Providers/Web/JSONValue.swift) | 保留字段的 JSONValue 响应，非逐一镜像 C# wire DTO 类。 |
| `Providers/Web/Netease/Api.cs` | [Providers/Web/Netease/NeteaseAPI.swift](../Sources/LyricifyLyricsHelper/Providers/Web/Netease/NeteaseAPI.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Providers/Web/Netease/EapiHelper.cs` | [Providers/Web/Netease/NeteaseAPI.swift](../Sources/LyricifyLyricsHelper/Providers/Web/Netease/NeteaseAPI.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Providers/Web/Netease/Response.cs` | [Providers/Web/JSONValue.swift](../Sources/LyricifyLyricsHelper/Providers/Web/JSONValue.swift) | 保留字段的 JSONValue 响应，非逐一镜像 C# wire DTO 类。 |
| `Providers/Web/Providers.cs` | [Helpers/ProviderHelper.swift](../Sources/LyricifyLyricsHelper/Helpers/ProviderHelper.swift) | 显式实例／传输注入代替全局客户端与全局代理。 |
| `Providers/Web/Proxy.cs` | [Providers/Web/HTTPTransport.swift](../Sources/LyricifyLyricsHelper/Providers/Web/HTTPTransport.swift) | 显式实例／传输注入代替全局客户端与全局代理。 |
| `Providers/Web/QQMusic/Api.cs` | [Providers/Web/QQMusic/QQMusicAPI.swift](../Sources/LyricifyLyricsHelper/Providers/Web/QQMusic/QQMusicAPI.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Providers/Web/QQMusic/Response.cs` | [Providers/Web/JSONValue.swift](../Sources/LyricifyLyricsHelper/Providers/Web/JSONValue.swift) | 保留字段的 JSONValue 响应，非逐一镜像 C# wire DTO 类。 |
| `Providers/Web/SodaMusic/Api.cs` | [Providers/Web/SodaMusic/SodaMusicAPI.swift](../Sources/LyricifyLyricsHelper/Providers/Web/SodaMusic/SodaMusicAPI.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Providers/Web/SodaMusic/Response.cs` | [Providers/Web/JSONValue.swift](../Sources/LyricifyLyricsHelper/Providers/Web/JSONValue.swift) | 保留字段的 JSONValue 响应，非逐一镜像 C# wire DTO 类。 |
| `Providers/Web/Spotify/Api.cs` | [Providers/Web/Spotify/SpotifyAPI.swift](../Sources/LyricifyLyricsHelper/Providers/Web/Spotify/SpotifyAPI.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Providers/Web/Spotify/Models.cs` | [Providers/Web/JSONValue.swift](../Sources/LyricifyLyricsHelper/Providers/Web/JSONValue.swift) | 保留字段的 JSONValue 响应，非逐一镜像 C# wire DTO 类。 |
| `Searchers/AppleMusicSearchResult.cs` | [Searchers/AppleMusicSearchResult.swift](../Sources/LyricifyLyricsHelper/Searchers/AppleMusicSearchResult.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/AppleMusicSearcher.cs` | [Searchers/AppleMusicSearcher.swift](../Sources/LyricifyLyricsHelper/Searchers/AppleMusicSearcher.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/Helpers/ArtistHelper.cs` | [Searchers/Helpers/ArtistHelper.swift](../Sources/LyricifyLyricsHelper/Searchers/Helpers/ArtistHelper.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/Helpers/CompareHelper.cs` | [Searchers/Helpers/CompareHelper.swift](../Sources/LyricifyLyricsHelper/Searchers/Helpers/CompareHelper.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/Helpers/MatchHelpers/ArtistMatch.cs` | [Searchers/Helpers/MatchHelpers/ArtistMatch.swift](../Sources/LyricifyLyricsHelper/Searchers/Helpers/MatchHelpers/ArtistMatch.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/Helpers/MatchHelpers/DurationMatch.cs` | [Searchers/Helpers/MatchHelpers/DurationMatch.swift](../Sources/LyricifyLyricsHelper/Searchers/Helpers/MatchHelpers/DurationMatch.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/Helpers/MatchHelpers/NameMatch.cs` | [Searchers/Helpers/MatchHelpers/NameMatch.swift](../Sources/LyricifyLyricsHelper/Searchers/Helpers/MatchHelpers/NameMatch.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/ISearchResult.cs` | [Searchers/Searcher.swift](../Sources/LyricifyLyricsHelper/Searchers/Searcher.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/ISearcher.cs` | [Searchers/Searcher.swift](../Sources/LyricifyLyricsHelper/Searchers/Searcher.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/KugouSearchResult.cs` | [Searchers/KugouSearchResult.swift](../Sources/LyricifyLyricsHelper/Searchers/KugouSearchResult.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/KugouSearcher.cs` | [Searchers/KugouSearcher.swift](../Sources/LyricifyLyricsHelper/Searchers/KugouSearcher.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/LRCLIBSearchResult.cs` | [Searchers/LRCLIBSearchResult.swift](../Sources/LyricifyLyricsHelper/Searchers/LRCLIBSearchResult.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/LRCLIBSearcher.cs` | [Searchers/LRCLIBSearcher.swift](../Sources/LyricifyLyricsHelper/Searchers/LRCLIBSearcher.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/MusixmatchSearchResult.cs` | [Searchers/MusixmatchSearchResult.swift](../Sources/LyricifyLyricsHelper/Searchers/MusixmatchSearchResult.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/MusixmatchSearcher.cs` | [Searchers/MusixmatchSearcher.swift](../Sources/LyricifyLyricsHelper/Searchers/MusixmatchSearcher.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/NeteaseSearchResult.cs` | [Searchers/NeteaseSearchResult.swift](../Sources/LyricifyLyricsHelper/Searchers/NeteaseSearchResult.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/NeteaseSearcher.cs` | [Searchers/NeteaseSearcher.swift](../Sources/LyricifyLyricsHelper/Searchers/NeteaseSearcher.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/QQMusicSearchResult.cs` | [Searchers/QQMusicSearchResult.swift](../Sources/LyricifyLyricsHelper/Searchers/QQMusicSearchResult.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/QQMusicSearcher.cs` | [Searchers/QQMusicSearcher.swift](../Sources/LyricifyLyricsHelper/Searchers/QQMusicSearcher.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/Searcher.cs` | [Searchers/Searcher.swift](../Sources/LyricifyLyricsHelper/Searchers/Searcher.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/SearcherHelper.cs` | [Searchers/SearcherHelper.swift](../Sources/LyricifyLyricsHelper/Searchers/SearcherHelper.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/Searchers.cs` | [Searchers/Searcher.swift](../Sources/LyricifyLyricsHelper/Searchers/Searcher.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/SearchersHelper.cs` | [Searchers/SearcherHelper.swift](../Sources/LyricifyLyricsHelper/Searchers/SearcherHelper.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/SodaMusicSearchResult.cs` | [Searchers/SodaMusicSearchResult.swift](../Sources/LyricifyLyricsHelper/Searchers/SodaMusicSearchResult.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/SodaMusicSearcher.cs` | [Searchers/SodaMusicSearcher.swift](../Sources/LyricifyLyricsHelper/Searchers/SodaMusicSearcher.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/SpotifySearchResult.cs` | [Searchers/SpotifySearchResult.swift](../Sources/LyricifyLyricsHelper/Searchers/SpotifySearchResult.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |
| `Searchers/SpotifySearcher.cs` | [Searchers/SpotifySearcher.swift](../Sources/LyricifyLyricsHelper/Searchers/SpotifySearcher.swift) | 对应能力落点；具体 Swift 入口和已知差异见 API 与兼容性章节。 |

---
