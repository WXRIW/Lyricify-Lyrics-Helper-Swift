#!/usr/bin/env python3
"""Check text/JSON edge fixtures offline or compare a fresh pinned C# run."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

PACKAGE = Path(__file__).resolve().parents[1]
FIXTURES = PACKAGE / "Tests/LyricifyLyricsHelperTests/Fixtures/TextEdges"
RUNNER = PACKAGE / "Tests/ReferenceTools/TextEdges"
COMMIT = "3fc579b029c24a1f54ebb2fd002ee3624c85c7e7"

def read(path):
    return json.loads(path.read_text(encoding="utf-8"))

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def check():
    manifest, expected, provenance = (read(FIXTURES / name) for name in ("manifest.json", "expected.json", "provenance.json"))
    if any(value["upstreamCommit"] != COMMIT for value in (manifest, expected, provenance)):
        raise ValueError("Unexpected source revision")
    ids = [case["id"] for case in manifest["cases"]]
    if len(ids) != len(set(ids)) or ids != [case["id"] for case in expected["cases"]]:
        raise ValueError("Missing or duplicate cases")
    observations = 0
    for item, result in zip(manifest["cases"], expected["cases"]):
        path = (FIXTURES / item["input"]).resolve()
        if not path.is_relative_to(FIXTURES.resolve()) or sha(path) != result["inputSHA256"]:
            raise ValueError(f"Input bytes changed: {item['id']}")
        if item["rawType"] != result["rawType"] or item["input"] != result["input"]:
            raise ValueError(f"Case identity changed: {item['id']}")
        for observation in result["observations"].values():
            if observation["status"] not in ("value", "error"):
                raise ValueError("Invalid observation")
            observations += 1
    for entry in provenance["observerFiles"]:
        if sha(PACKAGE / entry["path"]) != entry["sha256"]:
            raise ValueError(f"Observer changed: {entry['path']}")
    if sha(FIXTURES / "expected.json") != provenance["expectedSHA256"]:
        raise ValueError("Expected C# observations changed without provenance")
    cases = {item["id"]: item["observations"] for item in expected["cases"]}
    assert len(cases["lrc-inline-time"]["parse"]["value"]["lines"]) == 1
    assert cases["lrc-empty-eof"]["parse"]["value"]["lines"] == []
    assert cases["krc-invalid-language"]["parse"]["status"] == "value"
    assert cases["musix-status-string"]["parse"]["value"] is None
    assert cases["spotify-null-words"]["parse"]["value"]["lines"][0]["text"] is None
    print(f"Verified {len(ids)} text/JSON input hashes and {observations} C# observations; no .NET or network required")

def upstream_sources(upstream):
    def git(*args):
        return subprocess.check_output(["git", "-C", str(upstream), *args], text=True).strip()
    if git("rev-parse", "HEAD") != COMMIT or git("status", "--porcelain"):
        raise ValueError("Use a clean checkout at the pinned upstream revision")
    paths = sorted(path for path in (upstream / "Lyricify.Lyrics.Helper").rglob("*.cs") if not {"bin", "obj"}.intersection(path.relative_to(upstream).parts))
    return [{"path": str(path.relative_to(upstream)), "sha256": sha(path)} for path in paths]

def run(upstream, dotnet, output):
    sources = upstream_sources(upstream)
    subprocess.run([dotnet, "build", str(RUNNER / "TextEdgesReference.csproj"), f"-p:UpstreamRoot={upstream}", "--ignore-failed-sources", "-v:q"], check=True)
    subprocess.run([dotnet, str(RUNNER / "bin/Debug/net8.0/TextEdgesReference.dll"), str(FIXTURES / "manifest.json"), str(output)], check=True)
    return sources

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("check", "generate", "verify"))
    parser.add_argument("--upstream", type=Path)
    parser.add_argument("--dotnet", default=shutil.which("dotnet") or "dotnet")
    args = parser.parse_args()
    if args.action == "check":
        check()
        return
    if args.upstream is None:
        parser.error("--upstream is required for C# execution")
    upstream = args.upstream.resolve()
    if args.action == "generate":
        sources = run(upstream, args.dotnet, FIXTURES / "expected.json")
        observer = [RUNNER / name for name in ("Program.cs", "TextEdgesReference.csproj", "seed.py")]
        provenance = {"upstreamCommit": COMMIT, "sourceChanges": [], "targetFramework": "net8.0", "sources": sources,
            "observerFiles": [{"path": str(path.relative_to(PACKAGE)), "sha256": sha(path)} for path in observer], "expectedSHA256": sha(FIXTURES / "expected.json")}
        (FIXTURES / "provenance.json").write_text(json.dumps(provenance, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        check()
    else:
        check()
        with tempfile.TemporaryDirectory(prefix="lyricify-text-oracle-") as folder:
            path = Path(folder) / "expected.json"
            sources = run(upstream, args.dotnet, path)
            if sources != read(FIXTURES / "provenance.json")["sources"]:
                raise ValueError("Reference source hashes changed")
            fresh, expected = read(path), read(FIXTURES / "expected.json")
            fresh.pop("runtime", None)
            expected.pop("runtime", None)
            if fresh != expected:
                raise ValueError("Fresh C# observations differ from the committed oracle")
        print("Fresh unchanged-C# text/JSON oracle matches")

if __name__ == "__main__":
    main()
