# Lyricify Lyrics Helper Swift

[Lyricify Lyrics Helper](https://github.com/WXRIW/Lyricify-Lyrics-Helper) 的 Swift 迁移版本，将原版 C#/.NET 歌词工具库的解析、生成、搜索、解密和处理能力带到 Apple 平台，以独立 Swift Package 的形式提供。

支持 iOS 16+、macOS 13+，需要 Swift 5.9 或更新版本。运行时使用 Apple 系统框架和 zlib，无第三方 Swift Package 依赖。

## 主要功能

- 歌词格式识别、解析和生成
- 歌曲搜索、匹配与歌词获取
- 逐行、逐字歌词处理，支持翻译和来源提供的多语言发音
- 歌词优化、时间偏移、QRC/KRC 解密与中文简繁转换
- 保留来源歌词、发音声明、独立时标和对应的 UTF-16 范围

本库处理歌词源已有的发音，不提供中文拼音或日文罗马音的自动生成；播放器、渲染器、账号存储和缓存策略由使用本库的应用负责。

## 支持的歌词格式

| 格式 | 解析 | 生成 | 说明 |
| --- | :---: | :---: | --- |
| Lyricify Syllable | ✓ | ✓ | Lyricify 逐字歌词 |
| Lyricify Lines | ✓ | ✓ | Lyricify 逐行歌词 |
| LRC | ✓ | ✓ | 逐行歌词 |
| QRC | ✓ | ✓ | QQ 音乐逐字歌词 |
| KRC | ✓ | ✓ | 酷狗逐字歌词 |
| YRC | ✓ | ✓ | 网易云音乐逐字歌词 |
| TTML | ✓ | — | 逐行、逐字；支持 Apple Music 扩展 |
| Spotify（JSON） | ✓ | — | 未同步、逐行或逐字歌词 |
| Musixmatch（JSON） | ✓ | — | 未同步、逐行或逐字歌词 |

`ParseHelper` 和 `GenerateHelper` 提供统一的解析、生成入口。格式转换可能丢失目标格式无法表达的信息；解析容器或需要保留来源信息时，可使用 `parseSource`／`parseDetailed`。具体支持范围和数据损失见[Swift 迁移说明](Docs/Migration.md)。

## 歌曲搜索与在线接口

| 来源 | 歌词能力 | 其他常用接口 |
| --- | --- | --- |
| QQ 音乐 | 获取歌词及翻译 | 歌曲、专辑、歌单和播放链接 |
| 网易云音乐 | 获取 LRC、YRC 等歌词数据 | 歌曲、专辑和歌单 |
| 酷狗音乐 | 搜索歌词并获取 KRC | 歌曲搜索 |
| 汽水音乐 | 从曲目详情获取歌词信息 | 曲目详情 |
| Apple Music | 获取 TTML 歌词 | 曲目搜索 |
| Musixmatch | 获取逐字、逐行或未同步歌词及翻译 | 曲目匹配 |
| Spotify | 获取未同步、逐行或逐字歌词 | 曲目搜索 |
| LRCLIB | 获取同步或纯文本歌词 | 按曲目信息搜索、按 ID 查询 |

各来源提供对应的在线客户端和搜索器。调用方负责提供访问凭据；本库不读取应用的 Keychain 或浏览器 Cookie。网络接口采用 `async throws`，服务的实际可用性受账号、地区和服务变化影响。详细接口和配置见 [API 与格式约定](Docs/Migration.md)。

## 快速开始

本项目的 GitHub 仓库为 [Lyricify-Lyrics-Helper-Swift](https://github.com/WXRIW/Lyricify-Lyrics-Helper-Swift)，尚未发布版本标签。将两个项目放在合适位置后，可在消费方的 `Package.swift` 中添加本地路径依赖，路径按实际目录调整：

```swift
dependencies: [.package(path: "../Lyricify-Lyrics-Helper-Swift")],
targets: [
    .target(name: "MyApp", dependencies: [
        .product(name: "LyricifyLyricsHelper", package: "Lyricify-Lyrics-Helper-Swift")
    ])
]
```

解析歌词并生成 LRC：

```swift
import LyricifyLyricsHelper

let rawLyrics = "[00:01.000]第一句\n[00:03.000]第二句"
if let lyrics = try ParseHelper.parseLyrics(rawLyrics) {
    let lrc = GenerateHelper.generateString(lyrics, lyricsType: .lrc)
    print(lrc ?? "")
}
```

标准歌词模型使用整数毫秒；来源数据模型使用秒并保留独立偏移。使用来源模型时应避免重复应用偏移，详见[来源数据与发音](Docs/Migration.md)。

## 文档

[文档目录](Docs/README.md)参考原版项目的歌词、在线接口和发音说明，并链接到 Swift 迁移文档。原版示例使用 C#；Swift 接口和兼容差异见[迁移说明](Docs/Migration.md)。

在项目目录运行 `swift test` 可执行 Swift 包测试。测试使用合成输入、原版参考结果和模拟网络；它们不能证明真实账号或在线服务当前可用。

## Lyricify 家族

本项目是原版 Lyricify Lyrics Helper 的 Swift 迁移版本，为 Lyricify 系列应用和其他 Swift 项目提供可复用的歌词处理能力。

### Lyricify 主仓库

- [Lyricify App](https://github.com/WXRIW/Lyricify-App)：Lyricify 系列应用的介绍、下载与使用指南。

### Lyricify 系列的其他开源项目

- [Lyricify Lyrics Helper](https://github.com/WXRIW/Lyricify-Lyrics-Helper)：本项目迁移所依据的原版 .NET 歌词工具库。
- [Lyricify Backgrounds](https://github.com/WXRIW/Lyricify-Backgrounds)：可复用的动态背景渲染器。
- [Lyricify Lines Creator](https://github.com/WXRIW/Lyricify-Lines-Creator)：Lyricify Lines 逐行歌词打轴工具。

## 许可证

本项目采用 [Apache License 2.0](LICENSE)。原版来源与迁移说明见 [NOTICE](NOTICE)，第三方归属和许可说明见[第三方来源说明](Docs/Migration.md)。

## 感谢与支持

感谢原项目和 [@cnbluefire](https://github.com/cnbluefire)、[@Raspberry Kan](https://github.com/Raspberry-Monster) 的帮助与支持。

### 感谢以下第三方代码

- [LyricParser](https://github.com/HyPlayer/LyricParser)（MIT License）
- [163MusicLyrics](https://github.com/jitwxs/163MusicLyrics)（Apache-2.0 License）
