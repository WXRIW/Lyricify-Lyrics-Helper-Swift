// Offline matching oracle against unchanged C# product sources; synthetic inputs only.
using System.Globalization;
using Lyricify.Lyrics.Models;
using Lyricify.Lyrics.Searchers;
using Lyricify.Lyrics.Searchers.Helpers;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;

CultureInfo.CurrentCulture = CultureInfo.InvariantCulture;
CultureInfo.CurrentUICulture = CultureInfo.InvariantCulture;
Lyricify.Lyrics.Providers.Web.BaseApi.HttpClient = new HttpClient(new RejectNetwork());
if (args.Length != 1) throw new ArgumentException("Pass output.json");
var names = new JArray();
string?[] nameValues = { null, "", "  ", "North Star", "north  star", "North Star (Deluxe)", "North Star [Explicit]", "North Star (feat. A)",
    "North Star (with B)", "North Star (Live)", "North Star - Acoustic Version", "North Star (Acoustic)", "North Star (Special Edition)",
    "North Star (Bonus Track)", "North Stars", "North Spar", "East Field", "甲乙", "甲丙", "甲乙丙丁", "甲乙丙戊", "音樂", "音乐", "é😀", "é😀", "Test’Name", "Test'Name" };
foreach (var first in nameValues) foreach (var second in nameValues) {
    var value = CompareHelper.CompareName(first, second);
    names.Add(new JObject { ["first"] = first, ["second"] = second, ["match"] = value.HasValue ? (int)value : JValue.CreateNull(), ["score"] = CompareHelper.GetMatchScore(value) });
}
var artists = new JArray();
string[]?[] artistValues = { null, Array.Empty<string>(), new[] { " " }, new[] { "A" }, new[] { "a", "B" }, new[] { "A", "B", "C" },
    new[] { "A", "B", "C", "D", "E", "F" }, new[] { "A", "B", "C", "D", "E", "F", "G", "H" }, new[] { "Various" }, new[] { "群星" },
    new[] { "周杰倫" }, new[] { "周杰伦" }, new[] { "A", "A" }, new[] { "A long name" }, new[] { "A long", "B" }, new[] { " A " } };
foreach (var first in artistValues) foreach (var second in artistValues) {
    var value = CompareHelper.CompareArtist(first, second);
    artists.Add(new JObject { ["first"] = first == null ? JValue.CreateNull() : JArray.FromObject(first), ["second"] = second == null ? JValue.CreateNull() : JArray.FromObject(second),
        ["match"] = value.HasValue ? (int)value : JValue.CreateNull(), ["score"] = CompareHelper.GetMatchScore(value) });
}
var durations = new JArray();
int?[] durationValues = { null, 0, 100000, 100001, 100299, 100300, 100699, 100700, 101499, 101500, 103499, 103500, -100000 };
foreach (var first in durationValues) foreach (var second in durationValues) {
    var value = CompareHelper.CompareDuration(first, second);
    durations.Add(new JObject { ["first"] = first.HasValue ? first.Value : JValue.CreateNull(), ["second"] = second.HasValue ? second.Value : JValue.CreateNull(),
        ["match"] = value.HasValue ? (int)value : JValue.CreateNull(), ["score"] = CompareHelper.GetMatchScore(value) });
}
var tracks = new JArray();
var original = new TrackMultiArtistMetadata { Title = "North Star", Artists = new() { "A", "B" }, Album = "Field", AlbumArtists = new() { "A", "B" }, DurationMs = 100000 };
foreach (var name in new[] { "North Star", "North Star (Live)", "East Field" })
foreach (var artist in new[] { new[] { "A", "B" }, new[] { "A" }, new[] { "Z" } })
foreach (var album in new[] { "Field", "", "Other" })
foreach (var duration in new int?[] { null, 0, 100000, 102000, 200000 }) {
    var result = new SpotifySearchResult(name, artist, album, null, duration, "synthetic");
    tracks.Add(new JObject { ["title"] = name, ["artists"] = JArray.FromObject(artist), ["album"] = album,
        ["durationMs"] = duration.HasValue ? duration.Value : JValue.CreateNull(), ["match"] = (int)CompareHelper.CompareTrack(original, result) });
}
var aliases = new JArray();
foreach (var name in new[] { "Jay Chou", "jay chou", " A ", "  ", "Yorushika", "Aimer", "Yo-Yo Ma" })
    aliases.Add(new JObject { ["input"] = name, ["output"] = ArtistHelper.ChineselizeArtist(name) });
var output = new JObject { ["upstreamCommit"] = "3fc579b029c24a1f54ebb2fd002ee3624c85c7e7", ["culture"] = "Invariant", ["runtime"] = System.Runtime.InteropServices.RuntimeInformation.FrameworkDescription,
    ["names"] = names, ["artists"] = artists, ["durations"] = durations, ["track"] = JObject.FromObject(original), ["tracks"] = tracks, ["aliases"] = aliases,
    ["artistAliasCount"] = ArtistHelper.ArtistNamePairs.Count };
File.WriteAllText(args[0], output.ToString(Formatting.Indented) + "\n", new System.Text.UTF8Encoding(false));
Console.WriteLine($"Exported {names.Count} name, {artists.Count} artist, {durations.Count} duration, {tracks.Count} track and {aliases.Count} alias observations");
sealed class RejectNetwork : HttpMessageHandler {
    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken) => throw new InvalidOperationException("Network disabled");
}
