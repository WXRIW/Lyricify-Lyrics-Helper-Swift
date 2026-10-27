// Additional synthetic observations compiled against unchanged C# product files.
using System.Globalization;
using System.Security.Cryptography;
using Lyricify.Lyrics.Helpers;
using Lyricify.Lyrics.Models;
using Lyricify.Lyrics.Parsers;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;

CultureInfo.CurrentCulture = CultureInfo.InvariantCulture;
CultureInfo.CurrentUICulture = CultureInfo.InvariantCulture;
Lyricify.Lyrics.Providers.Web.BaseApi.HttpClient = new HttpClient(new RejectNetwork());
if (args.Length != 2) throw new ArgumentException("Pass manifest.json output.json");
var manifest = JObject.Parse(File.ReadAllText(args[0]));
var folder = Path.GetDirectoryName(Path.GetFullPath(args[0]))!;
var cases = new JArray();
foreach (JObject item in (JArray)manifest["cases"]!) {
    var bytes = File.ReadAllBytes(Path.Combine(folder, (string)item["input"]!));
    var input = File.ReadAllText(Path.Combine(folder, (string)item["input"]!));
    var type = Enum.Parse<LyricsRawTypes>((string)item["rawType"]!);
    var observations = new JObject {
        ["parse"] = Capture(() => Data(ParseHelper.ParseLyrics(input, type)))
    };
    if (type == LyricsRawTypes.Lrc) observations["only"] = Capture(() => Lines(LrcParser.ParseLyrics(input)));
    if (type == LyricsRawTypes.Yrc) {
        observations["only"] = Capture(() => Lines(YrcParser.ParseLyrics(input)));
        if ((bool?)item["bodyOnly"] == true) observations["body"] = Capture(() => Lines(YrcParser.ParseOnlyLyrics(input)));
    }
    if (type == LyricsRawTypes.Krc) observations["only"] = Capture(() => Lines(KrcParser.ParseLyrics(input)));
    if (type == LyricsRawTypes.Musixmatch) observations["ignoreSyllable"] = Capture(() => Data(MusixmatchParser.Parse(input, true)));
    cases.Add(new JObject { ["id"] = item["id"], ["input"] = item["input"], ["rawType"] = item["rawType"], ["inputSHA256"] = Convert.ToHexString(SHA256.HashData(bytes)).ToLowerInvariant(), ["observations"] = observations });
}
File.WriteAllText(args[1], new JObject { ["upstreamCommit"] = manifest["upstreamCommit"], ["culture"] = "Invariant", ["runtime"] = System.Runtime.InteropServices.RuntimeInformation.FrameworkDescription, ["cases"] = cases }.ToString(Formatting.Indented) + "\n", new System.Text.UTF8Encoding(false));
Console.WriteLine($"Exported {cases.Count} additional offline cases");

static JToken Capture(Func<JToken> action) {
    try { return new JObject { ["status"] = "value", ["value"] = action() }; }
    catch (Exception error) { return new JObject { ["status"] = "error", ["errorType"] = error.GetType().Name }; }
}
static JToken Value(object? value) => value == null ? JValue.CreateNull() : JToken.FromObject(value);
static JToken Data(LyricsData? value) {
    if (value == null) return JValue.CreateNull();
    return new JObject { ["fileType"] = Value(value.File?.Type.ToString()), ["syncType"] = Value(value.File?.SyncTypes.ToString()),
        ["additionalInfo"] = Value(value.File?.AdditionalInfo), ["trackMetadata"] = Value(value.TrackMetadata), ["writers"] = Value(value.Writers), ["lines"] = value.Lines == null ? JValue.CreateNull() : Lines(value.Lines) };
}
static JToken Lines(IEnumerable<ILineInfo> lines) => new JArray(lines.Select(Line));
static JToken Line(ILineInfo value) {
    // Empty syllable lists are legal parser outputs. Avoid accessing their
    // upstream throwing derived timing properties; compare stored data first.
    var empty = value is SyllableLineInfo sl && sl.Syllables.Count == 0;
    return new JObject { ["type"] = value.GetType().Name, ["text"] = value.Text, ["startTime"] = empty ? JValue.CreateNull() : Value(value.StartTime),
        ["endTime"] = empty ? JValue.CreateNull() : Value(value.EndTime), ["alignment"] = (int)value.LyricsAlignment,
        ["syllables"] = value is SyllableLineInfo syllableLine ? new JArray(syllableLine.Syllables.Select(s => new JObject { ["text"] = s.Text, ["startTime"] = s.StartTime, ["endTime"] = s.EndTime })) : JValue.CreateNull(),
        ["subLine"] = value.SubLine == null ? JValue.CreateNull() : Line(value.SubLine), ["translations"] = value is IFullLineInfo full ? Value(full.Translations) : JValue.CreateNull() };
}
sealed class RejectNetwork : HttpMessageHandler {
    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) => throw new InvalidOperationException("Network disabled");
}
