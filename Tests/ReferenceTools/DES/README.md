# QRC 改造 DES 参考结果

此运行器只编译 Helper 提交 `3fc579b029c24a1f54ebb2fd002ee3624c85c7e7` 中未经修改的 `Decrypter/Qrc/DESHelper.cs`，没有 NuGet 依赖。它记录两种模式的完整轮密钥和单块输出，而不是让 Swift 实现生成自己的预期值。密钥和明文均为合成字节模式。

使用 .NET 8 运行时和 SDK 8 或更新版本。将 `UPSTREAM` 设为该检出目录，从包根目录运行：

```sh
dotnet run --project Tests/ReferenceTools/DES/DESReference.csproj \
  -p:UpstreamRoot="$UPSTREAM" -- \
  "$UPSTREAM/Lyricify.Lyrics.Helper/Decrypter/Qrc/DESHelper.cs" \
  Tests/LyricifyLyricsHelperTests/Fixtures/Crypto/DES-oracle.json \
  Tests/LyricifyLyricsHelperTests/Fixtures/Crypto/SyntheticBOMEncryptedQRC.txt
```

初始夹具在 macOS arm64 上使用 SDK 8.0.404 和运行时 8.0.11 生成。没有修改任何原 Helper 源码文件，也没有将其复制到本项目。

夹具包含源码的 SHA-256，以核对编译时使用的原文件。这些值描述的是 QRC 改造版 DES，不是标准 DES。可选第三个参数会生成经 zlib 压缩的 QRC 容器，其中开头有两个 BOM、结尾有一个 BOM；固定的 C# DES 会加密零填充的数据块。预期解密字符串仅移除第一个 BOM。Swift 入口拒绝无效的模式、密钥、数据块和轮密钥尺寸，而不是复制 C# 的数组异常。
