# Swift 迁移说明

本文集中记录相对原版 C# 歌词库的 Swift API、来源数据、iOS 接入、第三方归属、兼容性、源码映射和历史验证。日常使用可先阅读 [文档目录](README.md) 与项目首页。历史测试结果只适用于当时的源码和环境。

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
| 详细来源扩展 | `ParseHelper.parseSource`、`parseDetailed`、`LyricsParseResult` |

播放器需要按原版消费 LRC offset 时，可使用 `SourceLyricsParser.parseUnnormalized(..., lrcPlaybackTiming: true)`；默认来源视图仍保留原始时间，详情及匹配限制见[来源数据](Migration.md)。

canonical 时间为整数毫秒；可缺失时间为 `Int?`，0 是有效值。详细来源模型使用秒，不改变原始时标。`Pronunciations` 保持语言首次插入顺序并按大小写不敏感查找。翻译字典不约定序列化顺序。Swift Codable 是本包结构，不能直接当作 Newtonsoft 的 JSON wire schema。

`Line.isSyllable` 判断枚举是否为逐字行类型，即使该类型的音节数组为空也为 true；具体 `SyllableLineInfo.isSyllable` 判断数组是否非空。

普通 `Line.text` 整体替换会降为普通行；需要逐字变换请使用 `mapText`，以免无意丢失组和发音。值类型复制不共享可变子项。原 C# 部分派生值有缓存，Swift 即时计算；空复合组使用空文本／0 边界，不触发下标崩溃。

`TtmlParser.parse` 默认开启简体替换与发音；两者可以分别关闭，并可传 `diagnostic` 回调。非法／超限 TTML 返回空模型；多数其他 parser 对无效数值或结构抛 `LyricsDecodingError`。默认入口对 unknown 与三个上游未接入容器返回 `nil`。来源入口对空／不可解析数据抛错。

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

生成器与上游一样不是完整来源档案导出器；需要无损保存请保存 `LyricsParseResult` 或原始输入。OffsetHelper 正值减时间，默认不递归 subLine；递归版本需显式使用 `offsetting(_:by:includingSubLines: true)`。来源发音时间独立，消费方不可用这项 canonical 变换暗改来源域。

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
| AppleMusicAPI | access/media-user token setter、storefront、search、getLyrics／getLyricsContainer／getTTML；locale 参数与显式 storefront/retry policy |
| MusixmatchAPI | MusixmatchOptions、token、track 搜索／解析、full lyrics、translations；request hook、注入发送／等待、间隔与重试 |
| SpotifyAPI | sp_dc／access token／OAuth callback、search／searchTrackCandidates、getLyrics；服务端时间与 TOTP、显式 cookie fallback |

`JSONValue` 保留对象、数组、null、整数／无符号整数／Decimal 与文本；下标缺失返回 `.null`，使用 `contains` 区分字段缺失和显式 null。原 C# 大量 Response 类通过此原始响应模型提供相同字段能力，另有歌词／候选便利结构，不生成数百个只存字段的类型。

Web API 使用 `async throws`。HTTP／服务状态与配置检查使用 `WebAPIError`；底层传输错误和 JSON 解码错误也可能直接抛出。取消不包装成网络错误。例如 LRCLIB 的请求或解析失败在 Swift 中抛错，原版对应入口会返回 null；迁移调用方须显式处理错误，不能把两者当作相同的失败契约。API setter 变更凭据会失效旧世代 token 刷新与响应。认证页面解析与 fallback 均为固定上游协议的适配，不访问用户浏览器、不自动获取外部账号。

### 搜索

八个 `*Searcher` 实现 `Searcher`，结果实现 `SearchResult` 并保留源 ID、raw、matchType 与所属客户端。`SearcherHelper`／`SearchersHelper` 创建或获取实例；`SearchHelper.search` 是便利入口。上游 match categories、权重、艺人别名和两轮查询扩展保留；同分候选稳定按来源顺序返回，取消会传播。App 通过 `CompareHelper.compareTrack` 获取匹配等级，再自行应用匹配门槛及候选排序策略。

上游 `IProvider` 本身为空、`Provider` 为抽象类型，三个 `*ProviderResult` getter 仍抛 NotImplemented。Swift 仅提供对应协议契约，不导出伪完成的占位结果实现。实际功能通过 Web API 和 Searcher 提供。

---

## 来源数据、时间与发音

默认的 `LyricsData` 对齐固定 C# 行为：整数毫秒、单个 `subLine`、LRC 来源偏移已经应用；TTML 选择与组合发音时保留所有支持的语言，但独立的发音时标不属于这个模型。`parseDetailed` 同时返回这个视图和来源扩展；`parseSource` 只计算来源视图，适合播放器适配层。

`SourceDocument` 使用秒数，原文和发音各有自己的 `SourceTimedWord`／`SourceTimedSyllable`，范围均以各自字符串的 UTF-16 code unit 计。范围不能当作 Swift `Character` 下标。背景组是数组，保留多组；应用另行负责排序、补尾和作者识别。来源解析本身会按格式提取或清理显示文本，不能将投影文本视为原始字节的副本。

文档 ID 是去除输入两端空白与 BOM 后的 UTF-8 文本 MD5；行 ID 再加投影行索引，背景 ID 追加背景索引路径。它们在相同投影下稳定，属于本实现标识，不是原始文件行号或来源服务的全局 ID。消费方可投影为自己的稳定标识。

`LyricsSourceInfo.originalText` 保存调用方输入字符串，包括 BOM、空白、CRLF 与实体拼写；它保存的是字符串，不能还原调用前已经丢失的字节编码。只有 `parseDetailed` 的 rawType 为 `.ttml` 时，`xml` 才有完整树；AppleJson 等容器的原始 JSON 仍保存在 `originalText`，不额外生成 `xml`。

XML 树保留元素和文本的顺序，属性保留完整限定名，值已由 XML 解码；CDATA 合并为文本，注释和处理指令不进入树。树包含所有语言轨、原始 begin/end 字符串、重复 key、未知关联以及缺失与空字段。原始实体拼写、CDATA 边界等词法信息应读取 `originalText`。对于没有唯一对应关系的发音，不凭时长猜测音节归属。消费方需要审计原始对应关系时使用这棵树，不能把应用选中的单条发音当成全部来源信息。

`SourceDocument.nativePronunciationLanguages == nil` 表示没有检测到声明；空数组表示声明存在而语言列表为空。声明存在但某行／背景没有内容时仍保留声明，不能据此改用本地生成发音。`LyricsSourceInfo` 另以 `hasNativePronunciationDeclaration` 和语言数组表达这一区别。`LyricsData` 的 `Pronunciations` 是有序、大小写不敏感的语言映射；共享组的覆盖优先于子项聚合，`pronunciationOverride = nil` 恢复聚合值。

原生发音关联使用未经 Unicode 规范化的精确 UTF-16 键；重复歌词键或同一键下重复语言条目不会被任意分配。发音文本自身的 `xml:lang` 优先于祖先声明，原始语言轨和声明仍保留。显式背景发音按身份关联，缺少身份时只有组数一致才按顺序对应；不明确时不为单个背景臆造发音。原生发音保留有内容的文字中的空格、换行与 `<br/>`，时间范围使用发音轨自身的完整时标；纯空白发音仍作为缺失处理。来源显示投影只选择原文语言或未标语言的发音；canonical 为兼容上游可能选择其他语言，因此二者不保证选出相同字符串。`parseDetailed` 保留 canonical 诊断，单独 `parseSource` 不提供同一组诊断。

来源 offset 未消费，`source.sourceOffset` 是来源投影最后识别到的全局声明。对于只有文件头单一 offset 的常见情形，播放端可将它应用一次；它不是任意 LRC 的逐行有效偏移。`sourceInfo.offsetDeclarations` 按原文顺序保存全部闭合的 `[offset:...]` 标签，包括同一行多标签和正文中的字面标签；`row` 是零基行号，`range` 是原始输入的绝对 UTF-16 范围，`rawValue` 和 `milliseconds` 保存原值及普通整数解释。`canonicalConsumption` 与 `canonicalMilliseconds` 由实际解析器记录，不以“出现标签”推断消费。LRC 状态机及 LYL/QRC/LYS/KRC 的有效开头元数据可能消费偏移，正文标签、无效数值、YRC/TTML 不因此被标记为已消费。LRC 负数的原版异常算术也按实际值记录，例如原文 `-500` 与解析器采用的 `-2500` 不会混为一项。旧缓存缺少新增字段时 `range` 为 nil、消费状态为 unknown。

默认来源投影保留原始行时间，`sourceOffset` 是最后识别的全局声明；标准 LRC 解析则按原版在读入每一行时消费当时的 offset。播放器可显式调用 `SourceLyricsParser.parseUnnormalized(..., lrcPlaybackTiming: true)`，以原版状态机的有效时间调整能与来源行匹配的时间，同时保留来源文本和未规范化行。此模式用于直接解析 LRC 文本；JSON 包络不会自动向内部 LRC 传递该选项。此模式下对每个已匹配行将 `start + sourceOffset` 应用一次；无法对应的来源行保留来源投影时间。默认 `parseSource`／`parseDetailed` 不启用此模式，仍可通过各声明的范围、消费状态与 `originalText` 审计原文。不要把 canonical 已偏移时间与 sourceOffset 再次组合。详细结果的全局消费标记仅在实际解析器接受了声明时标记为 consumed。

`LyricsParseResult.schemaVersion` 当前为 1；缺少版本或 diagnostics 的早期 Codable 数据分别按 1／空数组读取，其他版本拒绝解码。`diagnostics` 包含 origin、severity、稳定的 code 和 message，以及可用时的 lineKey／language／elementName。诊断目前由 TTML 决策点记录，不承诺每个格式或来源损失都有诊断。已有 `TtmlParser.parse` 字符串 diagnostic 回调保持可用。

`parseDetailed(.ttml)` 对 XML 只解码一次，再生成 canonical、来源投影和保存树；`parseSource` 保留独立来源入口。两者均禁止 DTD／外部实体。canonical 的默认限制为 4 Mi UTF-16 单元、200,000 节点和深度不超过 128；来源另要求输入不超过 8 MiB、元素少于 100,000、深度小于 128。仅超出 canonical 限制而仍可来源解析时，详细接口保留来源、返回空 canonical 并记录 resourceLimit；来源无法解析或超限则抛错。单独 canonical 入口的无效输入返回空 `LyricsData`，可通过回调取得原因。不能用来源投影代替 C# 对照测试。

`LyricsParseResult` 是不可变解析快照：版本、两种视图、来源记录与诊断不能分别回写。可取出 `LyricsData` 值副本执行 Prepare、裁剪或 offset；本版本没有承诺同步来源映射的结果级变换 API。需要新的对应关系时重新解析，不能把已变换的裸模型冒充原始快照的投影。

---

## Lyricify for iOS 接入

两个仓库采用平级目录：

```text
Projects/
├── Lyricify for iOS/
│   └── Packages/LyricifyCore/Package.swift
└── Lyricify-Lyrics-Helper-Swift/Package.swift
```

Core 通过 `../../../Lyricify-Lyrics-Helper-Swift` 依赖本包。App 对 Web API 的直接 import 使用 Xcode 显式 product 依赖；Widget 通过 Core 使用解析能力。

`HelperLyricsAdapter` 将 `SourceDocument` 转为原有 `LyricsDocument`，保留歌词、UTF-16 范围、单词／音节、背景、独立发音、原生声明、来源偏移和身份。原 `LyricsParser` 与 `LyricsCrypto` 保留薄适配入口，实际解析、解密由本包执行。Core 继续负责私有 Lyricify 协议、LQE 外壳、作者补识别、首尾行、纯音乐提示、缓存迁移及本地发音。Atmos 元数据的播放策略也留在应用中。

App 的 OnlineLyricsProvider 将公共源请求交给对应 API actor，保留候选映射、Apple 严格 storefront 和发音补取、QQ mobile-first 回退等已确立的应用行为。App 使用 Helper 的 `CompareHelper.compareTrack` 为候选计算匹配等级，再由应用自己的匹配门槛、来源顺序和候选选择策略决定采用结果；它不直接依赖 Helper Searcher 的最终排序。

包内不访问应用 Keychain、用户文件或 App Group。凭据由调用方显式传递。消费方必须把自己的取消、切歌和账号世代与请求绑定；新世代不得复用旧候选或迟到请求。

远端打包入口先验证本地包，再将两仓同步成相同平级布局。`--lyrics-helper-path` 可选择另一份本地 Helper 源码，但远端的名称与相对路径保持固定。包的源码摘要随打包日志保存；缺包或产品名错误会在 SSH 之前失败。发布为 Git 依赖后应锁定 tag/revision，避免漂移分支。

本包不包含 iOS UI 和动画。Core 测试、App 模拟响应测试、模拟器 UI 与真实账号／设备检查是不同证据；迁移后的构建与测试记录应分别说明。

---

## 来源及第三方归属

本文说明 Swift 源码发行包所包含的材料。生成的 `.build`、`.swiftpm`、`bin`、`obj` 和参考工具的 `.work` 目录由 `.gitignore` 排除，不属于发行输入。

### 固定的 Helper 源码

行为参考为 [Lyricify Lyrics Helper 的 3fc579b029c24a1f54ebb2fd002ee3624c85c7e7 版本](https://github.com/WXRIW/Lyricify-Lyrics-Helper/tree/3fc579b029c24a1f54ebb2fd002ee3624c85c7e7)，Copyright 2023 XY Wang, WXRIW，Apache-2.0。本仓库的 [LICENSE](../LICENSE) 保持与该版本逐字节一致。[NOTICE](../NOTICE) 标明 Swift 改编与保留的致谢。[上游源码映射](#上游源码与-swift-实际落点) 列出全部 113 个产品 C# 源文件；它是源码位置映射，不表示二进制、序列化或逐成员 API 等价。

`Sources/LyricifyLyricsHelper/Decrypter/QRCModifiedDES.swift` 依据该版本的 `Lyricify.Lyrics.Helper/Decrypter/Qrc/DESHelper.cs` 实现：协议中修改过的 DES S-box 值、密钥调度和字节顺序均为有意保留。`LyricsCrypto.decodeQRC` 使用该 Swift 实现；它不是标准 DES，也没有包含 Apple 的 CommonCrypto 实现。源码头部注明了参考来源及 Apache-2.0 声明。除已检查的固定 Helper 源码外，不对该文件另行声称更早的来源或许可证。

字符表、显式词序列、信息行关键词和艺人别名表改编自 Helper 中对应的源列表。这不等于包含 CHTCHSConv 二进制或其表数据。

### 保留的上游致谢

固定版本的 Helper README 感谢了以下项目，但未指出各项目具体贡献的文件或版本。此处保留这些致谢，不声称已将另行检查的某个版本的代码引入本 Swift 包。

| 项目 | 此处保留的声明与许可证 | 已检查的来源 |
| --- | --- | --- |
| LyricParser | Copyright (c) 2023 HyPlayer Team；[MIT](../NOTICE) | [项目许可证](https://github.com/HyPlayer/LyricParser/blob/master/LICENSE)，检查日期 2026-10-23 |
| 163MusicLyrics | Copyright 2017 jitwxs@foxmail.com；[Apache-2.0 及其声明](../NOTICE) | [项目许可证](https://github.com/jitwxs/163MusicLyrics/blob/master/LICENSE)，检查日期 2026-10-23 |

163MusicLyrics 的 Apache-2.0 许可证文本与本包保留的 Apache 标准许可证文本相同，另附该项目公开的版权声明。本包不包含这两个项目的二进制文件。

### 通用 Swift 源数据扩展

`Parsers/Source`、`LyricsParseResult`、`SourceModels` 和 Swift 加密包装层来自 Lyricify for iOS 开发的通用歌词解析与协议支持，并为保留来源数据和独立包作了调整。其目的是保留原始输入、时间、原生发音及语言／关联数据。这些是兼容 C# 模型之外的显式扩展，并不表示上游 C# API 已提供此来源模型。

本包不包含 iOS 应用中源自 Mobile 的首尾行裁剪、作者推断及纯音乐提示策略，也不包含应用 UI、播放、凭据、缓存、私有 Lyricify 服务策略和 LQE 容器。本包许可证不改变这些未包含的应用组件的许可。参见[来源数据](Migration.md)和 [iOS 接入](Migration.md)。

### 系统及仅供测试的依赖

Swift 运行时使用 Apple Foundation／URLSession、Foundation XML 解析、CommonCrypto、CryptoKit 和系统 zlib。`ChineseHelper.s2t`、`t2s` 与强制简繁转换使用平台 ICU 转换；非强制表转换使用 Helper 源码表。本包不包含系统框架的实现或 ICU 转换数据库。

可选的 C# 参考项目声明了外部 NuGet 依赖 Newtonsoft.Json 13.0.3 和 SharpZipLib 1.4.2（包元数据声明为 MIT），以及 CHTCHSConv 1.0.0。检查过的 CHTCHSConv 包不含许可证文件或许可证声明；其实现和数据未复制到 Swift 产品中。这些项目将包恢复到调用者的测试环境；本源码发行包不包含 `.dll`、`.nupkg` 或 NuGet 缓存。普通 `swift test` 使用已纳入仓库的合成夹具，不需要这些包。

上游 Demo 的原始歌曲文本不包含在本包中。参考工具可读取调用者提供的源码副本，并将完整 Demo 观察结果写入被忽略的 `.work`，用于本地对照。公开夹具包含合成短句和不含文本的 Demo 哈希／数量摘要，这不代表获得了重新分发服务返回歌词的许可。

---

## 兼容性基准

参考版本为 C# Helper 的提交 `3fc579b029c24a1f54ebb2fd002ee3624c85c7e7`。
随仓库保存的参考结果位于
`Tests/LyricifyLyricsHelperTests/Fixtures/Reference/expected.json`。它记录了
28 个自行编写的输入、全部 9 种解析器类型、全部 6 种生成目标、
12 个非 unknown 原始格式枚举值以及明确的模型契约。这些是对 C# 的观察结果，
并不表示当前 Swift 产品已通过全部检查。完整的重新生成与验证方法见
`Tests/ReferenceTools/README.md`。

首次运行使用 SDK 10.0.201、.NET runtime 8.0.11、`net8.0`、
固定区域设置与 LF 换行，平台为 macOS arm64。全部 113 个 C# 产品源码文件
均未经修改直接编译；上游 `netstandard2.1` 工程及其原始 Demo 没有被构建或修改。
首次完整构建无错误，有 9 条上游已有的可空性或已弃用 API 警告。
记录的源码哈希可用于检查这项测试编译适配。

12 个原始 Demo 输入也已在本地导出。11 个直接解析器输入返回模型；Apple 的
Demo 是 JSON 容器，统一入口 ParseHelper 返回 null。单独提取的 TTML 解析出
69 行。每个原始及派生用例也均经过全部 6 个生成器，结果已记录。
仓库只保存输入哈希、类型、数量与状态。包含原始歌曲歌词的生成结果保留在
被忽略的 `.work` 目录中，不纳入公开包。

### 不得悄然改变的已观察行为

| 契约 | 固定上游版本的观察结果 | Swift / iOS 的处理 |
| --- | --- | --- |
| 原始容器识别 | QrcFull、YrcFull 和 AppleJson 是可识别的枚举值，但 ParseHelper 没有相应解析分支，返回 null。 | 保留兼容入口；显式来源／容器适配器可以增加功能。 |
| LRC 偏移 | 正的 `[offset:500]` 在解析时减去 500 ms。后出现的头信息只影响其后解析的行。 | 为 iOS 保留原始时标／偏移来源信息；其 `sourceOffset` 独立处理，不得重复应用。 |
| 负 LRC 偏移 | 当前数字循环错误处理 `-`：`[offset:-500]` 后接 `[00:01.000]North` 会得到 3500 ms。 | 将其保留为固定版本的兼容观察结果；修正后的解析必须作为显式扩展。 |
| OffsetHelper 伴唱 | AddOffset 修改传入的主行／音节，不递归处理 SubLine。 | 兼容 helper 保留该行为。递归修改来源、伴唱或发音需要单独操作。 |
| 未知与零 | 未知行时间戳为 null；显式零时间戳保持为零。空音节组的派生属性可能抛错。 | 缺失的行时间保持可选，零仍为有效值。Swift 有意让空复合音节返回空文本／零边界，而不复现数组异常。 |
| 发音 | 复合组拥有各语言的专属文本；其他语言聚合子项。显式覆盖优先，赋值 null 后恢复聚合。 | 保留有序语言条目、选中语言、未分配文本和组归属。 |
| TTML 纯文本行 | 默认解析器丢弃既没有 begin 也没有带时标子项的合成 p 元素。 | 保留来源信息的扩展可以保留它；不要将扩展输出当作兼容模型。 |
| TTML 安全限制 | 默认发音解析禁止 DTD／外部解析，超过 4 Mi 个 UTF-16 单元、200,000 个节点或深度大于 128 时拒绝。无效 XML 返回空模型及可选诊断。 | 标准模型的限制遵循参考实现。来源投影另限制输入为 8 MiB、元素少于 100,000 个且深度小于 128。禁用发音的旧路径有所不同；来源 API 对来源无效的输入抛错。 |
| 字符串精度 | 生成的字符串包含各格式特有的舍入、空格和平台换行。Musixmatch 使用 C# float 和截断语义。 | 精确比较生成字符串和整数毫秒；不要用宽泛容差掩盖错误。 |
| 公开 API 清单 | 反射记录了 333 个类型／2,085 个声明成员，包括上游尚未完成的 Provider 外壳。 | 清单中存在不代表已经实现；应分别映射有效行为和未完成的外壳。 |

### 明确的 Swift 适配

Swift 值模型不保留 C# 引用身份或派生属性缓存。Codable 输出使用 Swift 格式，
不是 Newtonsoft 的线协议序列化。`ChineseHelper.toSC` / `toTC` 默认使用原始
字符表；`s2t` / `t2s` 和 `force: true` 使用 Apple ICU 转换，而非 CHTCHSConv。
使用平台词典并不意味着所有词组都完全等价。

对普通 Int32 时间戳，LRC 时间戳格式化遵循参考实现，先转换为 Float32 再截断。
超出范围的浮点到整数转换仍由 Swift 安全限制，不保证复现依赖平台的 C# 溢出行为。

QRC 文本解码恰好移除一个前导 BOM，保留额外和末尾的 BOM 字符，与固定 C# 行为一致。
KRC 也最多移除一个前导 BOM。固定版本的 C# KRC 解码器即使没有 BOM 也会无条件
移除第一个 UTF-16 代码单元；Swift 保留非 BOM 的首字符，作为明确的数据保留差异。
无效的块／密钥／IV 大小、损坏的压缩流和过度膨胀会在不安全内存访问或无界分配前
抛错，而不是复现运行时异常。

`DESHelper` 在两种模式下均提供协议专用的单块和三重 DES 密钥调度及操作。
4 种单密钥和 3 种三重密钥模式各在两种模式下，均对照未经修改的 C# 文件生成的
完整密钥调度和块输出进行检查。重新生成的源码与说明位于
`Tests/ReferenceTools/DES`；这些是 QRC 向量，不是标准 DES 向量。

DTO 专为差异测试设计，不宣称与 Newtonsoft 普通序列化的字节兼容。它包含内部
发音选择／覆盖状态，因为仅凭公开的聚合字符串无法发现信息丢失。可空字段与空集合
保持区分。初始测试集覆盖模型构造、解析、生成、TTML 选项、Apple 预处理及
+500 ms 偏移；它并未穷尽测试每个 helper、解密器、搜索器或网络端点。
应随对应实现增加这些观察结果。此运行器禁用了 Provider 请求；重放 HTTP 契约
和 Swift 传输测试属于独立阶段。

### 发音投影

标准 TTML 入口与固定版本的 C# 解析器对照。译文行键、agent 标识、发音行键
和伴唱身份均像参考实现一样，按精确的 UTF-16 序列比较；Unicode 规范等价的
不同写法不能作为可互换标识。重复行键或同一行和语言的重复条目不会被任意分配。
来源投影保留原始 XML 和原生声明状态，并读取发音文本或其祖先上最近的 `xml:lang`。
它拒绝有歧义的行键和重复语言条目，但有意将显示的发音限制在来源语言
（或未标记语言的轨道）；标准解析器可能回退选择其他语言。没有可用发音的原生声明
仍然是声明，不能据此生成替代文本。

Swift 语言键 helper 目前使用 Foundation 的不区分大小写比较；C# 实现使用
ordinal 不区分大小写比较。普通 BCP 47 语言标签使用 ASCII，但也接受非 ASCII 键，
不能保证不同运行时结果等价。这是已知兼容边界，不意味着 Unicode 大小写折叠完全一致。

### 来源与夹具许可

运行器编译调用方提供的 Apache-2.0 上游检出，不将其源码复制到本仓库。
随仓库保存的文本输入是新编写的测试短句，其格式语法遵循上游解析器；
原始 Demo 歌词文本不包含在内。未记录任何凭据、真实账号请求负载或响应。
Newtonsoft.Json 和 SharpZipLib 是声明采用 MIT 许可的外部测试依赖。
经检查的 CHTCHSConv 1.0.0 包没有许可元数据或附带许可；此工具不会将 DLL
或其转换数据复制到 Swift 包中。

### Web 传输与账号行为

8 个 Web API 客户端均为实例级 actor，可注入 `HTTPTransport`。
`URLSessionTransport` 接受指定的 session 或由宿主配置的 `URLSessionConfiguration`，
包括其代理设置。本库不安装进程级代理、Cookie 存储、凭据库或账号回调。
默认 session 为临时会话，不保存 Cookie，也不使用 URL 缓存。响应处理限制为
8 MiB，并将 `URLError.cancelled` 映射为 `CancellationError`。

`JSONValue` 保留未知来源字段、null、嵌套数组和整数 ID，不把整数经由 `Double`
转换。调用方可以检查原始容器或解码自己的 `Decodable` 类型。它不是 Newtonsoft
序列化的逐字节替代。QQ Mobile 响应在保留原始别名的同时，另提供预期的标准响应键
和清理后的歌曲列表。QQ `getLyricsRaw` 返回来源 XML；`getLyric` 解码方便调用的
`lyric`/`trans` 字段。`getLyrics` 在解密前使用 `QrcXMLUtils` 处理旧版损坏的 QQ
元数据，并在响应中保留原始 XML。

| 客户端 | 默认契约和显式宿主扩展 |
| --- | --- |
| Apple Music | 默认使用上游的 US/en-US 回退和 bearer 拒绝后的重试。`StorefrontPolicy.requireAuthenticated` 拒绝缺失 token、格式错误的资源类型和不明确的地区。`AuthorizationRetryPolicy.unauthorizedOrForbidden` 增加 iOS 应用有限的 401/403 刷新。`getTTML` 返回未裁剪的来源文本；`getLyricsContainer` 保留关系及其他所有字段。区域设置不决定账号 storefront。token 和 storefront 刷新在各实例内合并；账号变更使迟到的完成结果失效。 |
| Musixmatch | 默认 Android 选项、有限的请求／结果重试次数、串行请求间隔、续期和 CAPTCHA 识别遵循上游入口。`getFullLyricsRaw(trackID:expectedVanityID:)` 校验匹配身份。`searchTracksResponse` 和 `getLyricsResponse` 向自行排序或已选定候选项的宿主提供完整响应。`RequestRetryPolicy.tokenRenewalOnly` 支持应用更窄的重试策略。token 状态和续期属于实例，不是全局状态。 |
| Spotify | 实现两种 Pathfinder 哈希及 REST 搜索回退、服务器时间／TOTP、三个远端密钥来源及内置回退、HTTP 400 旧版 token 重试和匿名会话拒绝。`oauthTokenProvider` 将 OAuth 刷新委托给宿主；401 最多请求一次宿主刷新，403 则只使用单独配置的 `spDc`。Cookie 刷新合并，凭据变化会拒绝迟到结果。`search(query:limit:)` 是应用直接使用的 REST 搜索扩展。本包不提供 OAuth 登录或安全存储。 |
| NetEase | EAPI 和 WEAPI 请求编码器公开用于确定性测试。SearchNew 默认使用 `interface.music.163.com`；`useAlternativeHost` 保留应用的 `interface3.music.163.com` 路径。原始 EAPI `ar`/`al`/`dt`/`alia` 字段仍可使用；SearchNew 补充缺失的 `artists`/`album`/`duration`/`alias` 别名，不覆盖已有字段。WEAPI 使用每实例随机 ASCII 密钥；其 RSA 操作为原始模幂，而非 PKCS#1 加密。 |
| Kugou | 歌词搜索保留毫秒，以及下载 ID／access key 配对。旧版歌曲搜索路径使用 HTTPS，而非上游的 HTTP。 |
| Soda Music | 保留包含来源字段的搜索和 SEO 详情容器。设备／安装标识可注入；缺失时为实例生成。 |
| LRCLIB | 保留搜索、按元数据获取和按 ID 获取的响应，包括纯音乐和 null 歌词字段。时长以秒为单位。 |
| QQ Music | 提供桌面／移动版本，以及非歌词的专辑、歌手、歌单、榜单、歌曲和播放链接路径。移动请求使用参考实现的 Android 上下文，不带 Referer。候选排序及应用从 Mobile 到 Desktop 的回退由宿主策略决定。 |

凭据变化时，iOS 接入会创建新的客户端实例并同步使旧传输失效。它对不超过 3 秒的
数字 Retry-After 值保留一次有限的 HTTP 429 重试。私有 Lyricify 线协议服务仍在
iOS App/Core 中，不是本包的公开 Provider。Apple 的 en-GB 补充发音合并和独立的
Atmos 查询仍由应用策略处理。

LRCLIB Searcher 在首次请求失败或结果为空后使用完整关键词重试，同时向上传递取消。
Spotify 候选搜索遇到无效 JSON 时继续尝试下一个 Pathfinder 哈希，并排除 ID 或标题
为空白的候选项。上游 LRCLIB 客户端捕获请求和响应错误并返回 null；Swift LRCLIB
方法则抛错。迁移错误处理的调用方需要考虑这个可见差异；取消会向上传递。Swift 中
Searcher 对同分结果保持来源顺序，而上游排序不保证稳定。

模拟测试覆盖请求负载、响应投影、token 续期、并发刷新、取消、迟到的账号响应及
重要回退路径。测试使用合成凭据，不连接真实服务；模拟测试通过不代表服务当前可用
或接受真实账号凭据。

### 其他文本与 JSON 解析器观察

`Fixtures/TextEdges` 增加了 139 个自行编写的输入和来自同一未经修改的 C# 版本的
234 条观察结果。`Scripts/text_reference.py check` 离线校验输入、观察程序和预期结果
的哈希；`verify --upstream /path/to/checkout` 对照新运行的 C# 结果。精简 DTO 包含
存储的开始／结束时间、具体行类型、元数据、作者、伴唱、译文和音节。对于上游部分
空音节行会抛错的派生属性，DTO 不予包含。

默认文本解析器保留观察到的各格式空白和文件结束行为，包括 LRC 的 UTF-16 状态机、
带符号／溢出的 32 位时间运算、CR 与 LF 的处理、元数据替换和 YRC 制作人员行。
`CreditsInfo` 及其嵌套的 `Credit` 提供 YRC 时间戳、文本、图像和 Orpheus 字段。
基于 Newtonsoft 的解析路径接受测试覆盖的注释、单引号和尾随逗号，区分整数与浮点
状态 token，并根据有类型的来源字段转换标量值。这不意味着兼容 Newtonsoft.Json
接受的所有扩展。

4 项异常输入观察是有意保留的 Swift 差异，参考结果中未作更改。Spotify 缺少或
`words` 为 null，以及 Musixmatch 缺少富同步字符文本时，会抛出
`LyricsDecodingError.invalidFormat`，因为 Swift 行／词文本不可为空。LYS 末行的
隐式伴唱使用安全边界并保留伴唱，不复现 C# 越界异常。各项差异由独立测试命名并验证。

### 来源适配器的失败边界

同一响应中有可用的回退歌词时，来源投影可从无法读取的首选 NetEase 或 Musixmatch
表示中恢复。空的或格式错误的可选译文／发音不会丢弃主歌词；资源限制和密码学错误
仍会向上传递。已知歌词 JSON 容器即使格式错误也会作为 JSON 校验，而包含大括号的
普通文本仍视为纯文本。这些恢复规则不会改写固定版本标准解析器的观察结果。

Spotify UTF-16 长度和 LYS 属性在整数转换前检查；非有限数、小数或超出范围的错误值
会产生格式错误。LRC 间隔输出使用与其他标准时序运算相同的有界 Int32／原生回绕运算。
Apple Web API 请求使用 `media-user-token`，仅含空白的 TTML 字段允许回退，返回的
来源文本不会被裁剪。

---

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

## 本地验证

以下结果于 2026-10-23 对照上游 C# 提交 `3fc579b029c24a1f54ebb2fd002ee3624c85c7e7` 验证。

- 在独立仓库使用 Xcode 16.4 全新构建并运行 `swift test`，92 个 XCTest 测试方法通过，失败数为零。测试覆盖固定 C# 解析器／生成器／模型观察结果、TTML 选项和来源、文本／JSON 边界、时间算术、来源快照、加密、搜索匹配及八个模拟 Web 客户端。
- `Scripts/reference.py`、`ttml_reference.py`、`helper_reference.py` 和 `text_reference.py` 的 `check` 离线完整性检查通过。
- 来源观察结果包括 28 个基础输入、13 个 TTML 边界输入、139 个文本／JSON 输入及其 234 条观察结果、1,296 条匹配观察结果、六条边界时间模型观察结果和 14 组修改版 DES 密钥调度／数据块向量。夹具数量不等于独立测试方法数量。
- 仅依赖本包的临时消费方已为 macOS 和通用 iOS 模拟器（arm64 与 x86_64）编译，不包含也不引用 iOS 应用或 LyricifyCore。
- 随包提供的 Console 示例运行成功。集成后的 App 和 Widget 已使用 Xcode 16.4 为 iOS 模拟器构建，并在配置的远端构建主机上使用 Xcode 27.1／iPhoneOS SDK 27.1 构建；已核对远端源码摘要和下载的未签名 IPA 校验和。这是编译证据，不代表完成签名或安装测试。
- 从最终的平级依赖路径运行集成后的 iOS Core，原有 296 项测试通过；原有 golden 输出未重新录制。

公开远端仓库已经创建，但尚未创建第一个 tag。仓库提供 CI 配置，但不声称已有托管 CI 运行结果。测试使用合成夹具和模拟 HTTP；这些结果不能证明真实账号／服务可用、iOS 26／27 运行时行为或设备帧率。兼容范围和对畸形输入有意保留的差异见[兼容性说明](Migration.md)。
