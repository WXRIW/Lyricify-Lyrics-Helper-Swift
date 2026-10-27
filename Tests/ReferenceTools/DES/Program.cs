using System.Security.Cryptography;
using System.IO.Compression;
using System.Text;
using System.Text.Json;
using Lyricify.Lyrics.Decrypter.Qrc;

if (args.Length is < 2 or > 3)
    throw new ArgumentException("Usage: DESReference <original-DESHelper.cs> <output.json> [bom-qrc.txt]");

byte[][] Schedule() => Enumerable.Range(0, 16).Select(_ => new byte[6]).ToArray();
var cases = new[] {
    ("single-zero", false, "0000000000000000", "0000000000000000"),
    ("single-high-bits", false, "FFFFFFFFFFFFFFFF", "FEDCBA9876543210"),
    ("single-sequence", false, "0001020304050607", "0123456789ABCDEF"),
    ("single-mixed", false, "133457799BBCDFF1", "0123456789ABCDEF"),
    ("triple-zero", true, "000000000000000000000000000000000000000000000000", "0000000000000000"),
    ("triple-sequence", true, "000102030405060708090A0B0C0D0E0F1011121314151617", "FEDCBA9876543210"),
    ("triple-ascii", true, "303132333435363738396162636465666768696A6B6C6D6E", "0123456789ABCDEF")
};
var vectors = new List<object>();
foreach (var (name, triple, keyHex, inputHex) in cases)
foreach (var mode in new[] { DESHelper.DECRYPT, DESHelper.ENCRYPT }) {
    var key = Convert.FromHexString(keyHex);
    var input = Convert.FromHexString(inputHex);
    var output = new byte[8];
    byte[] flattened;
    if (triple) {
        var schedule = Enumerable.Range(0, 3).Select(_ => Schedule()).ToArray();
        DESHelper.TripleDESKeySetup(key, schedule, mode);
        DESHelper.TripleDESCrypt(input, output, schedule);
        flattened = schedule.SelectMany(rounds => rounds.SelectMany(row => row)).ToArray();
    } else {
        var schedule = Schedule();
        DESHelper.KeySchedule(key, schedule, mode);
        DESHelper.Crypt(input, output, schedule);
        flattened = schedule.SelectMany(row => row).ToArray();
    }
    vectors.Add(new { name, triple, mode, keyHex, inputHex,
        scheduleHex = Convert.ToHexString(flattened), outputHex = Convert.ToHexString(output) });
}
var result = new { schemaVersion = 1,
    upstreamCommit = "3fc579b029c24a1f54ebb2fd002ee3624c85c7e7",
    sourceSHA256 = Convert.ToHexString(SHA256.HashData(File.ReadAllBytes(args[0]))).ToLowerInvariant(),
    vectors };
File.WriteAllText(args[1], JsonSerializer.Serialize(result, new JsonSerializerOptions { WriteIndented = true }) + "\n");
if (args.Length == 3) {
    using var stream = new MemoryStream();
    using (var zlib = new ZLibStream(stream, CompressionLevel.SmallestSize, leaveOpen: true))
        zlib.Write(Encoding.UTF8.GetBytes("\uFEFF\uFEFFNorth\uFEFF"));
    var compressed = stream.ToArray();
    var padded = new byte[(compressed.Length + 7) / 8 * 8];
    compressed.CopyTo(padded, 0);
    var schedule = Enumerable.Range(0, 3).Select(_ => Schedule()).ToArray();
    DESHelper.TripleDESKeySetup(Encoding.ASCII.GetBytes("!@#)(*$%123ZXC!@!@#)(NHL"), schedule, DESHelper.ENCRYPT);
    var encrypted = new byte[padded.Length];
    for (var index = 0; index < padded.Length; index += 8) {
        var output = new byte[8];
        DESHelper.TripleDESCrypt(padded[index..(index + 8)], output, schedule);
        output.CopyTo(encrypted, index);
    }
    File.WriteAllText(args[2], Convert.ToHexString(encrypted) + "\n");
}
