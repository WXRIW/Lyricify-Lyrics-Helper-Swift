// Test-only observations of the unmodified pinned C# source APIs.
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;
using System.Net;
using Lyricify.Lyrics.Decrypter.Qrc;
using Lyricify.Lyrics.Providers.Web.AppleMusic;

internal static class ProviderReferenceObserver
{
    public static async Task Export(string inputPath, string outputPath)
    {
        var cases = JObject.Parse(File.ReadAllText(inputPath));
        var result = new JObject { ["upstreamCommit"] = cases["upstreamCommit"] };

        JObject Capture(JObject entry, Func<JToken> run)
        {
            var row = (JObject)entry.DeepClone();
            row.Remove("value");
            row.Remove("error");
            try { row["value"] = run(); }
            catch (Exception e) { row["error"] = e.GetType().FullName; }
            return row;
        }

        result["qrc"] = new JArray(((JArray)cases["qrc"]!).Cast<JObject>().Select(entry => Capture(entry, () =>
        {
            var root = XmlUtils.Create((string)entry["input"]!);
            var node = root.SelectSingleNode("//" + (string)entry["element"]!)!;
            var value = entry["attribute"] is JValue
                ? node.Attributes?[(string)entry["attribute"]!]?.InnerText
                : node.InnerText;
            return value is null ? JValue.CreateNull() : new JValue(value);
        })));

        result["apple"] = new JArray(((JArray)cases["apple"]!).Cast<JObject>().Select(entry => Capture(entry, () =>
        {
            var response = JsonConvert.DeserializeObject<LyricResponse>(entry["input"]!.ToString())!;
            response.NormalizeTtml();
            return response.Ttml is null ? JValue.CreateNull() : new JValue(response.Ttml);
        })));

        var qq = new JArray();
        foreach (JObject entry in (JArray)cases["qq"]!)
        {
            var row = (JObject)entry.DeepClone();
            row.Remove("value");
            row.Remove("error");
            try
            {
                Lyricify.Lyrics.Providers.Web.BaseApi.HttpClient = new HttpClient(new ResponseHandler((string)entry["input"]!));
                var response = await new Lyricify.Lyrics.Providers.Web.QQMusic.Api().GetLyricsAsync("synthetic");
                row["value"] = response is null ? JValue.CreateNull() : JObject.FromObject(response);
            }
            catch (Exception e) { row["error"] = e.GetType().FullName; }
            qq.Add(row);
        }
        result["qq"] = qq;

        File.WriteAllText(outputPath, result.ToString(Formatting.Indented) + "\n");
        Console.WriteLine($"Observed C# QRC={((JArray)result["qrc"]!).Count}, Apple={((JArray)result["apple"]!).Count}, QQ={qq.Count}");
    }

    private sealed class ResponseHandler(string raw) : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
            => Task.FromResult(new HttpResponseMessage(HttpStatusCode.OK) { Content = new StringContent(raw) });
    }
}
