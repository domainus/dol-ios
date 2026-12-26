#!/usr/bin/env python3
"""Generate AltStore / SideStore source.json from GitHub Releases."""

from __future__ import annotations

import argparse
import json
import os
import re
import urllib.error
import urllib.request
from pathlib import Path

USER_AGENT = "OpenAI File Downloader, XaiImageApiFetch/1.0"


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


def fetch_all_releases(repo: str) -> list[dict]:
    releases: list[dict] = []
    page = 1
    while True:
        url = f"https://api.github.com/repos/{repo}/releases?per_page=100&page={page}"
        try:
            batch = github_get(url)
        except urllib.error.HTTPError as err:
            if err.code == 404:
                return []
            raise
        if not isinstance(batch, list) or not batch:
            break
        releases.extend(batch)
        if len(batch) < 100:
            break
        page += 1
    return releases


def extract_version(tag: str, asset_name: str) -> str:
    for text in (tag, asset_name):
        m = re.search(r"(\d+\.\d+\.\d+(?:\.\d+)?)", text)
        if m:
            return m.group(1)
    return "0.1.0"


def parse_embedded_meta(body: str) -> dict:
    m = re.search(r"<!--\s*dol-ios-meta:\s*(\{.*?\})\s*-->", body or "", re.DOTALL)
    if not m:
        return {}
    try:
        parsed = json.loads(m.group(1))
        return parsed if isinstance(parsed, dict) else {}
    except json.JSONDecodeError:
        return {}


def extract_build_version(rel: dict, meta: dict) -> str:
    if meta.get("buildVersion"):
        return str(meta["buildVersion"])
    published = rel.get("published_at") or rel.get("created_at") or "2026-01-01T00:00:00Z"
    digits = re.sub(r"\D+", "", published)
    return digits[:10] if len(digits) >= 10 else "1"


def build_source(repo: str, branch: str, releases: list[dict]) -> dict:
    raw_base = f"https://raw.githubusercontent.com/{repo}/{branch}"
    modloader_versions: list[dict] = []
    lyra_versions: list[dict] = []

    # Sort newest first by published_at
    sorted_releases = sorted(
        releases,
        key=lambda r: r.get("published_at") or r.get("created_at") or "",
        reverse=True,
    )

    for rel in sorted_releases:
        if rel.get("draft"):
            continue
        tag = rel.get("tag_name", "")
        ipa_assets = [a for a in rel.get("assets", []) if a["name"].lower().endswith(".ipa")]
        if not ipa_assets:
            continue
        ipa = ipa_assets[0]
        raw_body = rel.get("body") or ""
        meta = parse_embedded_meta(raw_body)
        clean_desc = re.sub(r"<!--\s*dol-ios-meta:.*?-->", "", raw_body, flags=re.DOTALL).strip()
        version_entry = {
            "version": str(meta.get("version") or extract_version(tag, ipa["name"])),
            "buildVersion": extract_build_version(rel, meta),
            "date": rel.get("published_at") or rel.get("created_at"),
            "localizedDescription": (clean_desc or f"Upstream sync release {tag}")[:1500],
            "downloadURL": ipa["browser_download_url"],
            "size": ipa["size"],
            "minOSVersion": "16.0",
        }
        if tag.startswith("lyra-"):
            lyra_versions.append(version_entry)
        elif tag.startswith("modloader-"):
            modloader_versions.append(version_entry)

    def make_app(
        name: str,
        bundle_id: str,
        subtitle: str,
        description: str,
        icon_url: str,
        tint_color: str,
        versions: list[dict],
    ) -> dict:
        app: dict = {
            "name": name,
            "bundleIdentifier": bundle_id,
            "developerName": "DoL iOS Builder",
            "subtitle": subtitle,
            "localizedDescription": description,
            "iconURL": icon_url,
            "tintColor": tint_color,
            "category": "games",
            "versions": versions[:15],
            "appPermissions": {
                "entitlements": [],
                "privacy": {},
            },
        }
        if versions:
            latest = versions[0]
            app["version"] = latest["version"]
            app["versionDate"] = latest["date"]
            app["versionDescription"] = latest["localizedDescription"]
            app["downloadURL"] = latest["downloadURL"]
            app["size"] = latest["size"]
        return app

    apps: list[dict] = []

    if modloader_versions or not lyra_versions:
        apps.append(
            make_app(
                name="Degrees of Lewdity",
                bundle_id="com.domainus.dol",
                subtitle="English DoL + ModLoader with built-in Mod Browser & iCloud Save Sync",
                description=(
                    "English Degrees of Lewdity packaged with sugarcube-2-ModLoader inside a native iPhone/iPad shell. "
                    "Includes a 1-tap Mod Browser (curated catalog + any GitHub repo/URL), Files.app mod management, "
                    "responsive iPad scaling, and iCloud Drive save sync."
                ),
                icon_url=f"{raw_base}/altstore/icon.png",
                tint_color="#8D7DF1",
                versions=modloader_versions,
            )
        )

    if lyra_versions:
        apps.append(
            make_app(
                name="DoL Lyra (CN Pack)",
                bundle_id="com.domainus.dol.lyra",
                subtitle="Chinese-localized Lyra modpack (disable ModI18N in Mod Manager for English)",
                description=(
                    "Degrees of Lewdity DoL-Lyra integrated modpack (Chinese localization ModI18N enabled by default; "
                    "disable ModI18N in the in-game Mod Manager to switch to English). Includes built-in Mod Browser, "
                    "responsive iPad scaling, and iCloud Drive save sync."
                ),
                icon_url=f"{raw_base}/altstore/icon-lyra.png",
                tint_color="#4AA8F0",
                versions=lyra_versions,
            )
        )

    return {
        "name": "Degrees of Lewdity iOS",
        "identifier": "com.domainus.dol.source",
        "subtitle": "Auto-synced DoL ModLoader & Lyra IPAs for AltStore / SideStore",
        "description": (
            "Automated unsigned iOS IPA builds of Degrees of Lewdity (ModLoader and Lyra tracks) "
            "with native Files.app mod management and save export."
        ),
        "iconURL": f"{raw_base}/altstore/icon.png",
        "website": f"https://github.com/{repo}",
        "tintColor": "#8D7DF1",
        "apps": apps,
        "news": [],
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Update AltStore/SideStore source.json from GitHub Releases")
    parser.add_argument("--repo", default=os.environ.get("GITHUB_REPOSITORY", "domainus/dol-ios"))
    parser.add_argument("--branch", default="main")
    parser.add_argument("--output", type=Path, default=Path("altstore/source.json"))
    parser.add_argument("--releases-json", type=Path, help="Optional local JSON file of releases for offline testing")
    args = parser.parse_args()

    if args.releases_json:
        releases = json.loads(args.releases_json.read_text(encoding="utf-8"))
    else:
        releases = fetch_all_releases(args.repo)

    source = build_source(args.repo, args.branch, releases)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(source, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote {args.output} with {len(source['apps'])} app(s)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
