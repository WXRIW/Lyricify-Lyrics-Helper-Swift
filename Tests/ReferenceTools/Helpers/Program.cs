// Test-only observer. Product sources are compiled unchanged at the pinned commit.
using System.Globalization;
using Lyricify.Lyrics.Helpers;
using Lyricify.Lyrics.Generators;
using Lyricify.Lyrics.Helpers.General;
using Lyricify.Lyrics.Helpers.Optimization;
using Lyricify.Lyrics.Models;
using Lyricify.Lyrics.Parsers;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;
CultureInfo.CurrentCulture = CultureInfo.InvariantCulture;
CultureInfo.CurrentUICulture = CultureInfo.InvariantCulture;
Lyricify.Lyrics.Providers.Web.BaseApi.HttpClient = new HttpClient(new RejectNetwork());
if (args.Length != 1) throw new ArgumentException("Usage: HelpersReference output.json");
var strings = new[] { "", "  ", "a  b   c", "a,b, c", "a\r\n\n\nb", "i'm here and i know i'll go", "（  背景  ）", "甲乙ABC，中文", "abcかな", "かなabc", "한글", "123", "١٢٣", "：", "☀️", "😀", "傳統中文與歌词", "ßeta", "éclair", "e\u0301clair", "a\t\0b" };
var stringCases = new JArray(strings.Select(s => new JObject {
    ["input"] = s, ["duoSpaces"] = s.RemoveDuoSpaces(), ["tripleSpaces"] = s.RemoveTripleSpaces(),
    ["comma"] = s.FixCommaAfterSpace(), ["duoNewlines"] = s.RemoveDuoBackslashN(), ["carriageReturns"] = s.RemoveBackslashR(),
    ["controls"] = s.RemoveControlChars('\n'), ["fixIWords"] = s.FixIWords(), ["upperFirst"] = s.ToUpperFirst(0),
    ["brackets"] = string.IsNullOrWhiteSpace(s) ? JValue.CreateNull() : Value(s.RemoveFrontBackBrackets()),
    ["hasCJK"] = s.HasCJK(), ["hasCJKColon"] = s.HasCJK(true), ["isCJK"] = s.IsCJK(), ["isCJKColon"] = s.IsCJK(true),
    ["optimizeCJK"] = s.OptimizeCJK(), ["number"] = s.IsNumber(), ["emoji"] = s.ContainsEmoji(),
    ["toSC"] = s.ToSC(), ["toTC"] = s.ToTC(), ["canStartNewLine"] = s.CanStartNewLine()
}));
var comparisons = new JArray(new (string? Left, string? Right)[] {
    (null, null), (null, ""), (null, " "), ("", "\t\n"), ("same", "same"), (" same ", "same"),
    ("e\u0301", "é"), ("e\u0301", "e\u0301"), ("é", "É"), (" e\u0301 ", " é ")
}.Select(pair => new JObject {
    ["left"] = Value(pair.Left), ["right"] = Value(pair.Right),
    ["same"] = pair.Left!.IsSame(pair.Right!), ["whiteSpace"] = pair.Left!.IsSameWhiteSpace(pair.Right!), ["trim"] = pair.Left!.IsSameTrim(pair.Right!)
}));
var timeInputs = new[] { "", "1", "1.5", "1.050", "1:02", "1:02.3", "1:2:03.4", "1:2:3:4", "bad", "-1.5", " 123 ", "2147483647", "2147483648" };
var times = new JArray(timeInputs.Select(s => new JObject { ["input"] = s, ["value"] = Value(StringHelper.GetMillisecondsFromString(s)) }));
var explicitInputs = new[] { "nothing explicit", "fuck FUCK Fuck shit SHIT", "ass class grass-ass hoe shoes", "f**k s**t B*tch", "motherfucker bitch asshole damn", "Fxxk and f__k" };
var explicitCases = new JArray(explicitInputs.Select(s => new JObject { ["input"] = s, ["clean"] = Explicit.Clean(s), ["strong"] = Explicit.Clean(s, true), ["restored"] = Explicit.FixExplicit(s) }));
var instrumentalInputs = new string?[] { null, "", "Pure music", "Instrumental", "纯音乐，请欣赏", "纯音乐", "music", "[Instrumental]", "此歌曲为没有填词的纯音乐，请您欣赏" };
var instrumental = new JArray(instrumentalInputs.Select(s => new JObject { ["input"] = Value(s), ["value"] = InstrumentalHelper.IsInstrumental(s) }));
var infoCases = new JArray();
foreach (var texts in new [] { new [] { "Song - Artist", "词：作者", "曲：作者", "", "First lyric", "Second lyric", "制作人：作者", "" }, new [] { "Artist:", "hello", "作词：作者", "world" }, new [] { "", "", "first", "next" }, new [] { "one", "Composer: A", "two", "Lyrics: B", "" } }) {
    var lines = texts.Select(s => (ILineInfo)new LineInfo(s)).ToList();
    var metadata = new TrackMetadata { Title = "Song", Artist = "Artist" };
    infoCases.Add(new JObject { ["input"] = JArray.FromObject(texts), ["flags"] = JArray.FromObject(InfoLines.CheckInfoLines(lines, metadata)), ["heading"] = InfoLines.GetHeadingInfoLinesCount(lines, metadata), ["ending"] = InfoLines.GetEndingInfoLinesCount(lines, metadata) });
}
var optimizations = new JArray();
foreach (var texts in new [] { new [] { "hel", "lo", " ", "wor", "ld", "!", " " }, new [] { "甲", "乙", " ", "word", ",", "", " tail" }, new [] { " ", "A", "-", "B", " ", "C" } }) {
    foreach (var operation in new [] { "yrc", "musixmatch", "prepare" }) {
        var line = new SyllableLineInfo(texts.Select((s,i) => new SyllableInfo(s, i * 100, i * 100 + 100)));
        switch(operation) { case "yrc": Yrc.StandardizeYrcLyrics(line); break; case "musixmatch": Musixmatch.StandardizeMusixmatchLyrics(line); break; case "prepare": AppleMusic.PrepareLyrics(line); break; }
        optimizations.Add(new JObject { ["input"] = JArray.FromObject(texts), ["operation"] = operation, ["value"] = Line(line) });
    }
}
var capitalization = new JArray();
foreach (var texts in new [] { new [] { "HELLO. I AM HERE", "IT'S A TEST! GOOD", "ONE", "TWO", "THREE", "FOUR", "FIVE", "SIX", "SEVEN", "Mixed" }, new [] { "hello. i am here", "it's a test! good" }, new [] { "HELLO", "Mixed", "lower" } }) {
    var lines = texts.Select(s => (ILineInfo)new LineInfo(s)).ToList(); AppleMusic.CapitalizationNormalization(lines);
    capitalization.Add(new JObject { ["input"] = JArray.FromObject(texts), ["output"] = JArray.FromObject(lines.Select(x => x.Text)) });
}
var output = new JObject { ["upstreamCommit"] = "3fc579b029c24a1f54ebb2fd002ee3624c85c7e7", ["strings"] = stringCases, ["comparisons"] = comparisons, ["times"] = times, ["explicit"] = explicitCases, ["instrumental"] = instrumental, ["info"] = infoCases, ["optimizations"] = optimizations, ["capitalization"] = capitalization, ["modelContracts"] = ModelContracts(), ["timeBoundaries"] = TimeBoundaries() };
File.WriteAllText(args[0], output.ToString(Formatting.Indented) + "\n", new System.Text.UTF8Encoding(false));
Console.WriteLine("Exported helper transformations from unchanged C# sources");
static JToken Capture(Func<JToken> action) { try { return new JObject { ["status"] = "value", ["value"] = action() }; } catch(Exception e) { return new JObject { ["status"] = "error", ["errorType"] = e.GetType().FullName, ["parameter"] = Value((e as ArgumentException)?.ParamName) }; } }
static JToken Value(object? value) => value == null ? JValue.CreateNull() : JToken.FromObject(value);
static JToken Scalar<T>(T value) where T : Enum => new JObject { ["name"] = value.ToString(), ["rawValue"] = Convert.ToInt32(value) };
static JToken Languages(IEnumerable<KeyValuePair<string, IReadOnlyList<string>>> items) => new JArray(items.Select(x =>
    new JObject { ["language"] = x.Key, ["parts"] = JArray.FromObject(x.Value) }));
static JToken LanguagesMutable(Dictionary<string, List<string>> items) => Languages(items.Select(x =>
    new KeyValuePair<string, IReadOnlyList<string>>(x.Key, x.Value)));
static JToken Model(LyricsData? value)
{
    if (value == null) return JValue.CreateNull();
    return new JObject {
        ["type"] = value.GetType().Name,
        ["file"] = value.File == null ? JValue.CreateNull() : new JObject {
            ["type"] = Scalar(value.File.Type), ["syncType"] = Scalar(value.File.SyncTypes),
            ["additionalInfo"] = TypedObject(value.File.AdditionalInfo) },
        ["trackMetadata"] = TypedObject(value.TrackMetadata), ["writers"] = Value(value.Writers),
        ["lines"] = value.Lines == null ? JValue.CreateNull() : new JArray(value.Lines.Select(Line))
    };
}
static JToken TypedObject(object? item)
{
    if (item == null) return JValue.CreateNull();
    return new JObject { ["type"] = item.GetType().Name, ["properties"] = JObject.FromObject(item) };
}
static JToken Line(ILineInfo line)
{
    var result = new JObject {
        ["type"] = line.GetType().Name, ["text"] = line.Text, ["startTime"] = Value(line.StartTime), ["endTime"] = Value(line.EndTime),
        ["duration"] = Value(line.Duration), ["alignment"] = Scalar(line.LyricsAlignment), ["fullText"] = line.FullText,
        ["startTimeWithSubLine"] = Value(line.StartTimeWithSubLine), ["endTimeWithSubLine"] = Value(line.EndTimeWithSubLine),
        ["durationWithSubLine"] = Value(line.DurationWithSubLine),
        ["subLine"] = line.SubLine == null ? JValue.CreateNull() : Line(line.SubLine),
        ["syllables"] = line is SyllableLineInfo s ? new JArray(s.Syllables.Select(Syllable)) : JValue.CreateNull(),
        ["isSyllable"] = line is SyllableLineInfo sl ? Value(sl.IsSyllable) : JValue.CreateNull(),
        ["chineseTranslation"] = line is IFullLineInfo fl ? Value(fl.ChineseTranslation) : JValue.CreateNull(),
        ["translations"] = JValue.CreateNull(), ["pronunciations"] = JValue.CreateNull(),
        ["pronunciation"] = JValue.CreateNull(), ["pronunciationOverride"] = JValue.CreateNull(),
        ["pronunciationLanguage"] = JValue.CreateNull(), ["unassignedPronunciations"] = JValue.CreateNull()
    };
    if (line is IFullLineInfo full) {
        result["translations"] = new JArray(full.Translations.Select(x => new JObject { ["language"] = x.Key, ["text"] = x.Value }));
        result["pronunciation"] = Value(full.Pronunciation);
    }
    if (line is FullLineInfo f) {
        result["pronunciations"] = LanguagesMutable(f.Pronunciations); result["pronunciationOverride"] = Value(f.PronunciationOverride);
        result["pronunciationLanguage"] = Value(f.PronunciationLanguage);
    }
    if (line is FullSyllableLineInfo fs) {
        result["pronunciations"] = Languages(fs.Pronunciations); result["pronunciationOverride"] = Value(fs.PronunciationOverride);
        result["pronunciationLanguage"] = Value(fs.PronunciationLanguage); result["unassignedPronunciations"] = LanguagesMutable(fs.UnassignedPronunciations);
    }
    return result;
}
static JToken Syllable(ISyllableInfo syllable) => new JObject {
    ["type"] = syllable.GetType().Name, ["text"] = syllable.Text, ["startTime"] = syllable.StartTime, ["endTime"] = syllable.EndTime,
    ["duration"] = syllable.Duration,
    ["subItems"] = syllable is FullSyllableInfo group ? new JArray(group.SubItems.Select(x => Syllable(x))) : JValue.CreateNull(),
    ["pronunciations"] = syllable switch { FullSyllableInfo full => Languages(full.Pronunciations), SyllableInfo leaf => LanguagesMutable(leaf.Pronunciations), _ => JValue.CreateNull() },
    ["groupPronunciations"] = syllable is FullSyllableInfo f ? LanguagesMutable(f.GroupPronunciations) : JValue.CreateNull()
};
static JToken ModelContracts()
{
    var a = new SyllableInfo("甲", 0, 500); a.Pronunciations["zh-Latn-pinyin"] = new() { "jiǎ" }; a.Pronunciations["ja-Latn"] = new() { "kou" };
    var b = new SyllableInfo("乙", 500, 900); b.Pronunciations["zh-Latn-pinyin"] = new() { "yǐ" };
    var group = new FullSyllableInfo(new[] { a, b }); group.GroupPronunciations["ja-Latn"] = new() { "kou otsu" };
    var line = new FullSyllableLineInfo(new SyllableLineInfo(new ISyllableInfo[] { group }));
    line.Translations["zh"] = "合成测试"; line.Translations["en"] = "Synthetic test";
    line.SubLine = new FullLineInfo(new LineInfo("背景", 0, null));
    var initial = Line(line); line.Pronunciation = "override"; var overridden = Line(line); line.Pronunciation = null;
    var reset = Line(line); OffsetHelper.AddOffset(line, 500);
    return new JObject { ["initial"] = initial, ["explicitOverride"] = overridden, ["nilReset"] = reset, ["offsetPlus500"] = Line(line),
        ["nilVersusZero"] = new JArray(Line(new LineInfo("unknown")), Line(new LineInfo("zero", 0, 0))),
        ["emptySyllables"] = Capture(() => Line(new SyllableLineInfo(Array.Empty<ISyllableInfo>()))),
        ["emptyGroup"] = Capture(() => Syllable(new FullSyllableInfo(Array.Empty<SyllableInfo>()))) };
}

static JToken TimeBoundaries()
{
    var result = new JArray();
    foreach (var pair in new[] { (int.MaxValue, -2147483549), (int.MinValue, int.MaxValue), (int.MaxValue, int.MinValue), (0, int.MinValue), (int.MinValue, 0), (-100, 200) }) {
        var first = new SyllableInfo("a", pair.Item1, pair.Item2);
        var second = new SyllableInfo("b", pair.Item2, pair.Item1);
        var group = new FullSyllableInfo(new[] { first });
        var line = new SyllableLineInfo(new[] { first, second });
        var plain = new LineInfo("main", pair.Item1, pair.Item2) { SubLine = new LineInfo("sub", 0, 100) };
        var data = new LyricsData { Lines = new List<ILineInfo> { line } };
        var offsetLine = new LineInfo("offset", pair.Item1, pair.Item2);
        OffsetHelper.AddOffset(offsetLine, 100);
        result.Add(new JObject {
            ["start"] = pair.Item1, ["end"] = pair.Item2, ["syllable"] = Syllable(first), ["group"] = Syllable(group),
            ["plain"] = Line(plain), ["syllableLine"] = Line(line), ["offsetPlus100"] = Line(offsetLine),
            ["lys"] = LyricifySyllableGenerator.Generate(data).Replace("\r\n", "\n"), ["qrc"] = QrcGenerator.Generate(data).Replace("\r\n", "\n"),
            ["krc"] = KrcGenerator.Generate(data).Replace("\r\n", "\n"), ["yrc"] = YrcGenerator.Generate(data).Replace("\r\n", "\n")
        });
    }
    return result;
}

sealed class RejectNetwork : HttpMessageHandler { protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) => throw new InvalidOperationException("Reference runner may not access the network."); }
