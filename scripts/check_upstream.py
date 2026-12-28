#!/usr/bin/env python3
"""Check upstream DoLModLoaderBuild & DoL-Lyra releases against this repo's releases."""

from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path

USER_AGENT = "OpenAI File Downloader, XaiImageApiFetch/1.0"

TRACKS = {
    "modloader": {
        "upstream_repo": "Lyoko-Jeremie/DoLModLoaderBuild",
        "bundle_id": "com.domainus.dol",
        "display_name": "Degrees of Lewdity",
        "icon": "altstore/icon.png",
        "asset_pattern": "",
    },
    "lyra": {
        "upstream_repo": "DoL-Lyra/Lyra",
        "bundle_id": "com.domainus.dol.lyra",
        "display_name": "DoL Lyra",
        "icon": "altstore/icon-lyra.png",
        "asset_pattern": "",
    },
}


def github_get(url: str) -> object:
    headers = {
        "User-Agent": USER_AGENT,
        "Accept": "application/vnd.github+json",
    }
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if token:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=60) as resp:
        return json.loads(resp.read().decode("utf-8"))


def release_assets(repo: str) -> dict[str, set[str]]:
    assets: dict[str, set[str]] = {}
    page = 1
    while True:
        url = f"https://api.github.com/repos/{repo}/releases?per_page=100&page={page}"
        try:
            items = github_get(url)
        except urllib.error.HTTPError as err:
            if err.code == 404:
                return {}
            raise
        if not isinstance(items, list) or not items:
            break
        for rel in items:
            if "tag_name" in rel:
                assets[rel["tag_name"]] = {
                    asset["name"] for asset in rel.get("assets", [])
                    if asset.get("state") == "uploaded" and asset.get("size", 0) > 0
                }
        if len(items) < 100:
            break
        page += 1
    return assets


def extract_game_version(tag: str) -> str:
    m = re.search(r"dol[-_](\d+\.\d+\.\d+(?:\.\d+)?)", tag, re.IGNORECASE)
    if m:
        return m.group(1)
    m = re.search(r"v(\d+\.\d+\.\d+(?:\.\d+)?)", tag, re.IGNORECASE)
    if m:
        return m.group(1)
    m = re.search(r"(\d+\.\d+\.\d+(?:\.\d+)?)", tag)
    return m.group(1) if m else "0.1.0"


def read_wrapper_revision() -> int:
    ver_file = Path(__file__).resolve().parent.parent / "VERSION"
    if ver_file.is_file():
        text = ver_file.read_text(encoding="utf-8").strip()
        if text.isdigit() and int(text) >= 1:
            return int(text)
    return 1


def make_release_tag(track: str, upstream_tag: str, wrapper_rev: int) -> str:
    base: str
    if track == "modloader":
        dol_m = re.search(r"dol-(\d+\.\d+\.\d+(?:\.\d+)?)", upstream_tag, re.IGNORECASE)
        ml_m = re.search(r"^v?(\d+\.\d+\.\d+)", upstream_tag)
        sha_m = re.search(r"([0-9a-f]{7})[0-9a-f]{33}$", upstream_tag)
        if dol_m:
            parts = ["modloader", dol_m.group(1)]
            if ml_m:
                parts.append(f"ml{ml_m.group(1)}")
            if sha_m:
                parts.append(sha_m.group(1))
            base = "-".join(parts)
        else:
            safe = re.sub(r"[^A-Za-z0-9._-]+", "-", upstream_tag).strip("-")
            base = f"{track}-{safe[:56]}"
    else:
        safe = re.sub(r"[^A-Za-z0-9._-]+", "-", upstream_tag).strip("-")
        base = f"{track}-{safe[:56]}"
    return f"{base}-r{wrapper_rev}" if wrapper_rev > 1 else base


def main() -> int:
    parser = argparse.ArgumentParser(description="Check upstream DoL releases for auto-sync")
    parser.add_argument("--repo", default=os.environ.get("GITHUB_REPOSITORY", "domainus/dol-ios"))
    parser.add_argument("--tracks", default="modloader,lyra", help="Comma-separated tracks to check")
    parser.add_argument("--force", action="store_true", help="Include tracks even if tag already exists")
    parser.add_argument("--github-output", default=os.environ.get("GITHUB_OUTPUT"))
    args = parser.parse_args()

    wrapper_rev = read_wrapper_revision()
    wanted_tracks = [t.strip() for t in args.tracks.split(",") if t.strip()]
    published = {} if args.force else release_assets(args.repo)

    pending: list[dict] = []
    for track in wanted_tracks:
        if track not in TRACKS:
            print(f"Unknown track: {track}", file=sys.stderr)
            return 2
        cfg = TRACKS[track]
        upstream_repo = cfg["upstream_repo"]
        rel = github_get(f"https://api.github.com/repos/{upstream_repo}/releases/latest")
        if not isinstance(rel, dict) or "tag_name" not in rel:
            continue
        upstream_tag = rel["tag_name"]
        release_tag = make_release_tag(track, upstream_tag, wrapper_rev)
        base_game_version = extract_game_version(upstream_tag)
        # Append wrapper revision (e.g., 0.5.12.13.2) so AltStore/SideStore detects wrapper updates even on same upstream DoL version
        app_version = f"{base_game_version}.{wrapper_rev}" if wrapper_rev > 1 else base_game_version
        files = published.get(release_tag, set())
        stem = f"DoL-{track}-{app_version}"
        reuse_ipa = f"{stem}.ipa" in files
        if reuse_ipa and f"{stem}-native-macOS.zip" in files:
            print(f"[up-to-date] {track}: {release_tag}", file=sys.stderr)
            continue

        published_at = rel.get("published_at") or rel.get("created_at") or "2026-01-01T00:00:00Z"
        build_digits = re.sub(r"\D+", "", published_at)
        upstream_build = build_digits[:12] if len(build_digits) >= 12 else "1"
        now_build = dt.datetime.now(dt.timezone.utc).strftime("%Y%m%d%H%M")
        build_number = now_build if (args.force or wrapper_rev > 1) else max(upstream_build, now_build)
        pending.append(
            {
                "track": track,
                "reuse_ipa": reuse_ipa,
                "upstream_repo": upstream_repo,
                "upstream_tag": upstream_tag,
                "upstream_url": rel.get("html_url", f"https://github.com/{upstream_repo}/releases/tag/{upstream_tag}"),
                "release_tag": release_tag,
                "game_version": app_version,
                "build_number": build_number,
                "bundle_id": cfg["bundle_id"],
                "display_name": cfg["display_name"],
                "icon": cfg["icon"],
                "asset_pattern": cfg["asset_pattern"],
            }
        )
        print(f"[new] {track}: {release_tag} (upstream {upstream_tag})", file=sys.stderr)

    matrix_json = json.dumps({"include": pending})
    has_updates = "true" if pending else "false"

    if args.github_output:
        with open(args.github_output, "a", encoding="utf-8") as fh:
            fh.write(f"has_updates={has_updates}\n")
            fh.write(f"matrix={matrix_json}\n")

    print(json.dumps({"has_updates": bool(pending), "pending": pending}, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
