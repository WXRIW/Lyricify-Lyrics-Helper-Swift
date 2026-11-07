#!/usr/bin/env python3
"""Generate/check the C# oracle; ordinary fixture checks do not require .NET."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

PACKAGE = Path(__file__).resolve().parents[1]
TOOLS = PACKAGE / "Tests/ReferenceTools"
FIXTURES = PACKAGE / "Tests/LyricifyLyricsHelperTests/Fixtures/Reference"
COMMIT = "3fc579b029c24a1f54ebb2fd002ee3624c85c7e7"

def read(path):
    return json.loads(path.read_text(encoding="utf-8"))

def write(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def command(args):
    return subprocess.check_output([str(x) for x in args], text=True).strip()

def check():
    manifest, expected = read(FIXTURES / "manifest.json"), read(FIXTURES / "expected.json")
    if manifest["upstreamCommit"] != COMMIT or expected["upstreamCommit"] != COMMIT:
        raise ValueError("Unexpected upstream commit")
    ids = [x["id"] for x in manifest["cases"]]
    if len(ids) != len(set(ids)) or ids != [x["id"] for x in expected["cases"]]:
        raise ValueError("Fixture IDs differ or are duplicated")
    for entry, result in zip(manifest["cases"], expected["cases"]):
        path = FIXTURES / entry["input"]
        if not path.resolve().is_relative_to(FIXTURES.resolve()):
            raise ValueError("Fixture path leaves the fixture directory")
        if sha(path) != result["inputSHA256"] or path.stat().st_size != result["inputBytes"]:
            raise ValueError(f"Input changed: {entry['id']}")
        if entry["rawType"] != result["rawType"]:
            raise ValueError(f"Raw type changed: {entry['id']}")
        if len(result["observations"]["generate"]) != 6:
            raise ValueError("Each input must observe all six generators")
    # Check a few semantic sentinels to detect broken observers/accidental empty baselines.
    by_id = {x["id"]: x["observations"] for x in expected["cases"]}
    positive = by_id["lrc-offset-positive"]["parseExplicit"]["value"]["lines"]
    assert positive[0]["startTime"] == 500
    multi = by_id["ttml-multilingual-background"]["parseExplicit"]["value"]["lines"][0]
    assert multi["syllables"][0]["type"] == "FullSyllableInfo" and len(multi["pronunciations"]) == 2
    assert multi["subLine"]["pronunciation"] == "bǐng"
    assert expected["modelContracts"]["nilReset"] == expected["modelContracts"]["initial"]
    assert expected["modelContracts"]["offsetPlus500"]["subLine"]["startTime"] == 0
    for name in ["qrc-full-unhandled", "yrc-full-unhandled", "apple-json-unhandled"]:
        assert by_id[name]["parseExplicit"]["value"] is None
    print(f"Verified {len(ids)} inputs, hashes, six-generator observations and model sentinels")

def build(upstream, dotnet):
    upstream = upstream.resolve()
    if command(["git", "-C", upstream, "rev-parse", "HEAD"]) != COMMIT:
        raise ValueError("Reference checkout is not at the pinned commit")
    if command(["git", "-C", upstream, "status", "--porcelain"]):
        raise ValueError("Reference checkout must be clean")
    restore = ["--no-restore"] if (TOOLS / "obj/project.assets.json").exists() else ["--ignore-failed-sources"]
    subprocess.run([dotnet, "build", str(TOOLS / "LyricsReference.csproj"), f"-p:UpstreamRoot={upstream}", *restore, "-v:q"], check=True)
    return [dotnet, str(TOOLS / "bin/Debug/net8.0/LyricsReference.dll")]

def provenance(upstream, dotnet):
    files = sorted((upstream / "Lyricify.Lyrics.Helper").rglob("*.cs"))
    files = [p for p in files if "obj" not in p.relative_to(upstream).parts and "bin" not in p.relative_to(upstream).parts]
    return {"upstreamRepository": "https://github.com/WXRIW/Lyricify-Lyrics-Helper", "upstreamCommit": COMMIT,
        "sdkVersion": command([dotnet, "--version"]), "targetFramework": "net8.0", "culture": "Invariant", "sourceChanges": [],
        "compilationAdaptations": ["Compile original product sources directly into test runner targeting net8.0 instead of product netstandard2.1; do not run Demo."],
        "dependencies": {"CHTCHSConv": "1.0.0", "Newtonsoft.Json": "13.0.3", "SharpZipLib": "1.4.2"},
        "sources": [{"path": str(p.relative_to(upstream)), "sha256": sha(p)} for p in files]}

def demos(upstream, runner):
    # Private output only. Full demo lyrics are not licensed here for republication.
    work = TOOLS / ".work/upstream-demos"
    work.mkdir(parents=True, exist_ok=True)
    types = {"AppleSyllableDemo": "AppleJson", "KrcDemo": "Krc", "LrcDemo": "Lrc", "LsMixQrcDemo": "LyricifySyllable",
        "LyricifyLinesDemo": "LyricifyLines", "LyricifySyllableDemo": "LyricifySyllable", "MusixmatchDemo": "Musixmatch", "QrcDemo": "Qrc",
        "SpotifyDemo": "Spotify", "SpotifySyllableDemo": "Spotify", "SpotifyUnsyncedDemo": "Spotify", "YrcDemo": "Yrc"}
    entries = []
    for name, raw_type in types.items():
        path = upstream / "Lyricify.Lyrics.Demo/RawLyrics" / (name + ".txt")
        entries.append({"id": name, "input": str(path), "rawType": raw_type})
    write(work / "manifest.json", {"upstreamCommit": COMMIT, "cases": entries})
    subprocess.run(runner + [str(work / "manifest.json"), str(work / "expected.json")], check=True)
    results = read(work / "expected.json")
    summary = {"upstreamCommit": COMMIT, "environment": results["environment"], "publication": "Only hashes, types and counts; lyrics/model text stays in ignored local .work.", "cases": []}
    for case in results["cases"]:
        parsed = case["observations"]["parseExplicit"]
        summary["cases"].append({"id": case["id"], "rawType": case["rawType"], "inputSHA256": case["inputSHA256"], "inputBytes": case["inputBytes"],
            "parseStatus": parsed["status"], "parseReturnedNull": parsed.get("value") is None, "lineCount": len((parsed.get("value") or {}).get("lines") or []),
            "generatorStatuses": {k: v["status"] for k, v in case["observations"]["generate"].items()}})
    # The original Apple demo is an API envelope, not TTML. Observe its null
    # ParseHelper result above, then separately exercise the embedded TTML.
    apple = read(upstream / "Lyricify.Lyrics.Demo/RawLyrics/AppleSyllableDemo.txt")
    ttml = apple["data"][0]["attributes"]["ttml"]
    (work / "AppleSyllableDemo.embeddedTTML.txt").write_text(ttml, encoding="utf-8")
    write(work / "embedded-manifest.json", {"upstreamCommit": COMMIT, "cases": [{"id": "AppleSyllableDemo.embeddedTTML", "input": "AppleSyllableDemo.embeddedTTML.txt", "rawType": "Ttml"}]})
    subprocess.run(runner + [str(work / "embedded-manifest.json"), str(work / "embedded-expected.json")], check=True)
    embedded = read(work / "embedded-expected.json")["cases"][0]
    parsed = embedded["observations"]["parseExplicit"]
    summary["derivedCases"] = [{"id": embedded["id"], "extraction": "data[0].attributes.ttml", "inputSHA256": embedded["inputSHA256"],
        "inputBytes": embedded["inputBytes"], "parseStatus": parsed["status"], "parseReturnedNull": parsed.get("value") is None,
        "lineCount": len((parsed.get("value") or {}).get("lines") or []), "generatorStatuses": {k: v["status"] for k, v in embedded["observations"]["generate"].items()}}]
    write(FIXTURES / "upstream-demo-summary.json", summary)
    print("Exported 12 upstream demos locally; wrote text-free public summary")

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["check", "generate", "verify", "demos", "verify-providers"])
    parser.add_argument("--upstream", type=Path)
    parser.add_argument("--dotnet", default=shutil.which("dotnet") or "dotnet")
    args = parser.parse_args()
    if args.action == "check":
        check()
        return
    if args.upstream is None:
        parser.error("--upstream is required for generation/verification")
    runner = build(args.upstream, args.dotnet)
    if args.action == "demos":
        demos(args.upstream.resolve(), runner)
        return
    if args.action == "verify-providers":
        fixture = FIXTURES.parent / "ProviderReference/observations.json"
        with tempfile.TemporaryDirectory(prefix="lyrics-provider-reference-") as temporary:
            output = Path(temporary) / "observations.json"
            subprocess.run(runner + ["--providers", str(fixture), str(output)], check=True)
            if read(fixture) != read(output):
                raise ValueError("Fresh C# provider observations differ from the committed fixture")
        print("All 17 fresh C# provider observations match committed fixtures")
        return
    with tempfile.TemporaryDirectory(prefix="lyrics-reference-") as temporary:
        output = Path(temporary) / "expected.json"
        subprocess.run(runner + [str(FIXTURES / "manifest.json"), str(output)], check=True)
        if args.action == "generate":
            shutil.copyfile(output, FIXTURES / "expected.json")
            write(FIXTURES / "provenance.json", provenance(args.upstream.resolve(), args.dotnet))
            subprocess.run(runner + ["--api", str(FIXTURES / "public-api.json")], check=True)
        else:
            expected, actual = read(FIXTURES / "expected.json"), read(output)
            # Environment is metadata, but newline changes within generator strings remain significant.
            expected.pop("environment", None); actual.pop("environment", None)
            if expected != actual:
                raise ValueError("C# observations differ from committed fixture; review differences before regenerating")
            print("All fresh C# observations match committed fixtures")
    check()

if __name__ == "__main__":
    main()
