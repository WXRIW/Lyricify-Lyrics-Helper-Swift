# 匹配参考结果

`matching.json` 包含提交 `3fc579b029c24a1f54ebb2fd002ee3624c85c7e7` 的合成 C# 观察结果，覆盖名称规范化／相似度、艺人数组、时长边界、可选字段评分权重和别名。不使用在线服务或真实歌曲歌词。生成源码为 `Tests/ReferenceTools/Searchers/Program.cs`。

在包根目录中，使用固定 C# 源码的干净检出运行：

```sh
dotnet run --project Tests/ReferenceTools/Searchers/SearchersReference.csproj \
  -p:UpstreamRoot=/path/to/Lyricify-Lyrics-Helper -- \
  Tests/LyricifyLyricsHelperTests/Fixtures/Searchers/matching.json
```

基线使用 invariant culture 和 .NET 8.0.11。源码未经修改直接纳入构建，HTTP 发送请求会被拒绝。不要仅为了使 Swift 测试通过而覆盖此基线。生成后删除临时 bin/obj 文件夹。

Swift 适配有意传播取消，而不是返回空结果。配置好的 API actor 会传给搜索器，并由结果持有；注册表归实例所有，而非静态凭据存储。相同匹配等级保持来源顺序；C# `List.Sort` 不保证同分顺序稳定。普通来源失败遵循原版的可选值／空结果行为，而直接调用 Web API 保留结构化错误详情。Spotify 认证错误和 Musixmatch 多候选方法仍会传播错误。

`SearcherParityTests` 检查 1,296 项观察结果（729 个名称对、256 个艺人对、169 个时长对、135 个综合分数和 7 个别名），以及完整的 2,077 行别名数量。C# 使用序数相等比较的地方不使用 Swift 可将规范等价字符串视为相等的 `String` 比较；参考结果包含分解和预组合形式的名称。强制转换为简体中文目前使用包的平台转换，而非引入 CHTCHSConv 转换数据；已测试的中文案例一致，但不声称整个转换词表完全相同。

`SearcherTests` 通过可注入 HTTP 传输重放八个来源的合成响应，检查查询级别、最低等级、回退偏好、候选分组、来源 ID 和未知字段、时长单位、认证失败与取消。这些离线测试不证明当前服务可用，也不证明已认证账号的行为。
