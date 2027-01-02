#!/usr/bin/env python3
"""Render the release page's Artifacts list with each build's own hash.

Why this exists
---------------
The boot screen and the in-game watermark print BuildInfo.buildId(): the short
commit hash the binary was compiled from, with a trailing '+' when tracked files
differed from HEAD (source/BuildInfo.hx). Every build writes the same facts to
export/symbols/<platform>-release/build.json through the <postbuild> hook.

The release job reads that manifest for every platform instead of assuming all
platforms agree, and prints the committed value next to each artifact. A missing
manifest (an older build run, or the iOS manifest that older runs did not upload)
falls back to the commit the build run itself reports.

Usage
-----
    python3 tools/release_hashes.py release [--fallback-commit f246ba0] [--ios-skipped]

`release` is the directory actions/download-artifact filled: one subdirectory per
artifact. The markdown list goes to stdout; warnings stay on stderr so they only
land in the workflow log.

`--ios-skipped` omits the iOS row: iOS IPA publication is paused from v0.2.3 on
(too many bugs unless someone submits a PR to help fix them), so a release from
that version on has no iOS manifest and must not claim an iOS build hash.
"""

import argparse
import json
import os
import sys

# (display label, artifact directory name) in the order the release page lists them.
IOS_ARTIFACT = "SeiunEngine-ios-device-buildinfo"
ENTRIES = [
    ("Linux x64", "SeiunEngine-linux-x64-symbols"),
    ("Windows x64", "SeiunEngine-windows-x64-symbols"),
    ("macOS x64", "SeiunEngine-mac-x64-symbols"),
    ("macOS arm64 (experimental)", "SeiunEngine-mac-arm64-symbols"),
    ("Android arm64 (APK)", "SeiunEngine-android-arm64-symbols"),
    ("Android armv7 (APK)", "SeiunEngine-android-armv7-symbols"),
    ("iOS Device (IPA)", IOS_ARTIFACT),
]


def read_hash(release_dir: str, artifact: str):
    """BuildInfo.buildId() of this platform, or None when its manifest is absent."""
    path = os.path.join(release_dir, artifact, "build.json")
    try:
        with open(path, encoding="utf-8") as handle:
            manifest = json.load(handle) or {}
    except (OSError, ValueError):
        return None
    git = manifest.get("git") or {}
    commit = str(git.get("commit") or "").strip()
    if commit == "" or commit == "unknown":
        return None
    return commit + ("+" if git.get("dirty") else "")


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("release_dir", help="directory filled by actions/download-artifact")
    parser.add_argument(
        "--fallback-commit",
        default="",
        help="short commit to show when a platform has no build.json (older build run)",
    )
    parser.add_argument(
        "--ios-skipped",
        action="store_true",
        help="omit the iOS entry (IPA publication is paused from v0.2.3 on)",
    )
    args = parser.parse_args(argv)

    fallback = args.fallback_commit.strip()
    rows = []
    missing = []
    for label, artifact in ENTRIES:
        if args.ios_skipped and artifact == IOS_ARTIFACT:
            continue
        value = read_hash(args.release_dir, artifact)
        if value is None:
            missing.append(label)
            value = fallback or "unknown"
        rows.append((label, value))

    for label, value in rows:
        print("- %s — `%s`" % (label, value))

    if missing:
        print(
            "::warning::no build.json for: %s - using the build run's commit"
            % ", ".join(missing),
            file=sys.stderr,
        )
    values = {value for _, value in rows}
    if len(values) > 1:
        print(
            "::warning::platform build hashes differ: "
            + ", ".join("%s=%s" % (label, value) for label, value in rows),
            file=sys.stderr,
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
