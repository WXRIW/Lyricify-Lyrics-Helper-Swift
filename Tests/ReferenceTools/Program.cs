// Test-only observer for unmodified Apache-2.0 upstream sources.
using System.Globalization;
using System.Security.Cryptography;
using Lyricify.Lyrics.Helpers;
using Lyricify.Lyrics.Models;
using Lyricify.Lyrics.Parsers;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;

CultureInfo.CurrentCulture = CultureInfo.InvariantCulture;
CultureInfo.CurrentUICulture = CultureInfo.InvariantCulture;
CultureInfo.DefaultThreadCurrentCulture = CultureInfo.InvariantCulture;
CultureInfo.DefaultThreadCurrentUICulture = CultureInfo.InvariantCulture;
// Parsing observations reject requests. Provider observations replace this
// client with an in-memory handler; neither mode contacts a real service.
Lyricify.Lyrics.Providers.Web.BaseApi.HttpClient = new HttpClient(new RejectNetwork());
if (args.Length == 3 && args[0] == "--providers") {
    await ProviderReferenceObserver.Export(args[1], args[2]);
    return;
}
if (args.Length != 2) throw new ArgumentException("Usage: LyricsReference manifest.json output.json");
if (args[0] == "--api") {
    File.WriteAllText(args[1], API().ToString(Formatting.Indented) + "\n", new System.Text.UTF8Encoding(false));
    Console.WriteLine("Exported public API inventory");
    return;
}
var manifestPath = Path.GetFullPath(args[0]);
var manifest = JObject.Parse(File.ReadAllText(manifestPath));
var root = Path.GetDirectoryName(manifestPath)!;
var cases = new JArray();
foreach (JObject entry in (JArray)manifest["cases"]!)
{
    var path = Path.Combine(root, (string)entry["input"]!);
    var bytes = File.ReadAllBytes(path);
    var input = File.ReadAllText(path); // Same BOM decoding as the upstream demo.
    var rawType = Enum.Parse<LyricsRawTypes>((string)entry["rawType"]!);
    var observations = new JObject
    {
        ["detected"] = Capture(() => Scalar(TypeHelper.GetLyricsTypes(input))),
        ["parseAuto"] = Capture(() => Model(ParseHelper.ParseLyrics(input))),
        ["parseExplicit"] = Capture(() => Model(ParseHelper.ParseLyrics(input, rawType)))
    };
    if (rawType == LyricsRawTypes.Ttml)
    {
        var diagnostics = new List<string>();
        observations["ttmlWithDiagnostics"] = Capture(() => Model(TtmlParser.Parse(input, true, true, diagnostics.Add)));
        observations["diagnostics"] = JArray.FromObject(diagnostics);
        observations["ttmlNoPronunciation"] = Capture(() => Model(TtmlParser.Parse(input, true, false)));
        observations["ttmlOriginalChinese"] = Capture(() => Model(TtmlParser.Parse(input, false, true)));
        observations["applePrepared"] = Capture(() => {
            var value = TtmlParser.Parse(input);
            Lyricify.Lyrics.Helpers.Optimization.AppleMusic.PrepareLyrics(value.Lines!);
            return Model(value);
        });
    }
    var generated = new JObject();
    foreach (var target in new[] { LyricsTypes.LyricifySyllable, LyricsTypes.LyricifyLines, LyricsTypes.Lrc, LyricsTypes.Qrc, LyricsTypes.Krc, LyricsTypes.Yrc })
        generated[target.ToString()] = Capture(() => {
            // Each generator receives a fresh input: mutations cannot affect later observations.
            var value = ParseHelper.ParseLyrics(input, rawType);
            return Value(GenerateHelper.GenerateString(value!, target));
        });
    observations["generate"] = generated;
    observations["offsetPlus500"] = Capture(() => {
        var value = ParseHelper.ParseLyrics(input, rawType);
        if (value?.Lines != null) OffsetHelper.AddOffset(value.Lines, 500);
        return Model(value);
    });
    cases.Add(new JObject { ["id"] = entry["id"], ["input"] = entry["input"], ["rawType"] = rawType.ToString(),
        ["inputSHA256"] = Convert.ToHexString(SHA256.HashData(bytes)).ToLowerInvariant(), ["inputBytes"] = bytes.Length,
        ["observations"] = observations });
}
var output = new JObject
{
    ["schemaVersion"] = 1,
    ["upstreamCommit"] = manifest["upstreamCommit"],
    ["environment"] = new JObject { ["culture"] = "Invariant", ["runtime"] = System.Runtime.InteropServices.RuntimeInformation.FrameworkDescription,
        ["os"] = System.Runtime.InteropServices.RuntimeInformation.OSDescription, ["architecture"] = System.Runtime.InteropServices.RuntimeInformation.ProcessArchitecture.ToString(),
        ["newLine"] = Environment.NewLine, ["targetFramework"] = "net8.0", ["network"] = "rejected" },
    ["cases"] = cases,
    ["modelContracts"] = ModelContracts()
};
File.WriteAllText(args[1], output.ToString(Formatting.Indented) + "\n", new System.Text.UTF8Encoding(false));
Console.WriteLine($"Exported {cases.Count} offline cases to {Path.GetFileName(args[1])}");

static JToken Capture(Func<JToken> action)
{
    try { return new JObject { ["status"] = "value", ["value"] = action() }; }
    catch (Exception e) { return new JObject { ["status"] = "error", ["errorType"] = e.GetType().FullName,
        ["parameter"] = Value((e as ArgumentException)?.ParamName) }; }
}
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
    var line = new FullSyllableLineInfo(new ISyllableInfo[] { group }.ToSyllableLine());
    line.Translations["zh"] = "合成测试"; line.Translations["en"] = "Synthetic test";
    line.SubLine = new FullLineInfo(new LineInfo("背景", 0, null));
    var initial = Line(line); line.Pronunciation = "override"; var overridden = Line(line); line.Pronunciation = null;
    var reset = Line(line); OffsetHelper.AddOffset(line, 500);
    return new JObject { ["initial"] = initial, ["explicitOverride"] = overridden, ["nilReset"] = reset, ["offsetPlus500"] = Line(line),
        ["nilVersusZero"] = new JArray(Line(new LineInfo("unknown")), Line(new LineInfo("zero", 0, 0))),
        ["emptySyllables"] = Capture(() => Line(new SyllableLineInfo(Array.Empty<ISyllableInfo>()))),
        ["emptyGroup"] = Capture(() => Syllable(new FullSyllableInfo(Array.Empty<SyllableInfo>()))) };
}
static JToken API()
{
    var flags = System.Reflection.BindingFlags.Public | System.Reflection.BindingFlags.Instance | System.Reflection.BindingFlags.Static | System.Reflection.BindingFlags.DeclaredOnly;
    return new JArray(typeof(LyricsData).Assembly.GetExportedTypes().Where(t => t.Namespace?.StartsWith("Lyricify.Lyrics", StringComparison.Ordinal) == true)
        .OrderBy(t => t.FullName, StringComparer.Ordinal).Select(t => new JObject {
            ["name"] = t.FullName, ["kind"] = t.IsEnum ? "enum" : t.IsInterface ? "interface" : t.IsValueType ? "struct" : "class",
            ["abstract"] = t.IsAbstract, ["baseType"] = Value(t.BaseType?.FullName),
            ["interfaces"] = new JArray(t.GetInterfaces().Select(i => i.ToString()).OrderBy(x => x, StringComparer.Ordinal)),
            ["members"] = new JArray(t.GetMembers(flags).Where(m => m.MemberType is System.Reflection.MemberTypes.Constructor or System.Reflection.MemberTypes.Method or System.Reflection.MemberTypes.Property or System.Reflection.MemberTypes.Field)
                .Where(m => m is not System.Reflection.MethodInfo mi || !mi.IsSpecialName)
                .OrderBy(m => m.ToString(), StringComparer.Ordinal).Select(m => new JObject {
                    ["kind"] = m.MemberType.ToString(), ["signature"] = m.ToString(),
                    ["static"] = m switch { System.Reflection.MethodBase mb => Value(mb.IsStatic), System.Reflection.FieldInfo ff => Value(ff.IsStatic),
                        System.Reflection.PropertyInfo pp => Value((pp.GetGetMethod() ?? pp.GetSetMethod())?.IsStatic), _ => JValue.CreateNull() },
                    ["readable"] = m is System.Reflection.PropertyInfo property ? Value(property.GetGetMethod() != null) : JValue.CreateNull(),
                    ["writable"] = m is System.Reflection.PropertyInfo writableProperty ? Value(writableProperty.GetSetMethod() != null) : JValue.CreateNull(),
                    ["constant"] = m is System.Reflection.FieldInfo f && f.IsLiteral ? Value(f.GetRawConstantValue()) : JValue.CreateNull(),
                    ["parameters"] = m is System.Reflection.MethodBase method ? new JArray(method.GetParameters().Select(p => new JObject {
                        ["name"] = p.Name, ["type"] = p.ParameterType.ToString(), ["optional"] = p.IsOptional,
                        ["defaultValue"] = p.HasDefaultValue ? Value(p.DefaultValue) : JValue.CreateNull()
                    })) : JValue.CreateNull()
                }))
        }));
}
sealed class RejectNetwork : HttpMessageHandler
{
    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) =>
        throw new InvalidOperationException("Network is disabled in the reference runner.");
}
static class ReferenceConstruction
{
    public static SyllableLineInfo ToSyllableLine(this IEnumerable<ISyllableInfo> values) => new(values);
}
