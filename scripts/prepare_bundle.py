#!/usr/bin/env python3
"""Prepare ios/GameBundle from a DoL, DoL-ModLoader, or DoL-Lyra zip release."""

from __future__ import annotations

import argparse
import datetime as dt
import fnmatch
import json
import os
import re
import shutil
import sys
import tempfile
import urllib.request
import zipfile
from pathlib import Path

USER_AGENT = "OpenAI File Downloader, XaiImageApiFetch/1.0"

UPSTREAM_REPOS = {
    "modloader": "Lyoko-Jeremie/DoLModLoaderBuild",
    "lyra": "DoL-Lyra/Lyra",
}


def http_headers(accept: str | None = None) -> dict[str, str]:
    headers = {"User-Agent": USER_AGENT}
    if accept:
        headers["Accept"] = accept
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if token:
        headers["Authorization"] = f"Bearer {token}"
    return headers


def fetch_json(url: str) -> dict:
    req = urllib.request.Request(url, headers=http_headers("application/vnd.github+json"))
    with urllib.request.urlopen(req, timeout=60) as resp:
        return json.loads(resp.read().decode("utf-8"))


def download_file(url: str, dest: Path) -> Path:
    dest.parent.mkdir(parents=True, exist_ok=True)
    req = urllib.request.Request(url, headers=http_headers())
    with urllib.request.urlopen(req, timeout=300) as resp, open(dest, "wb") as out:
        shutil.copyfileobj(resp, out)
    return dest


def extract_game_version(text: str) -> str:
    # Prefer explicit dol-<ver> (e.g., v2.101.1-dol-0.5.12.13) before generic v<ver>
    m = re.search(r"dol[-_](\d+\.\d+\.\d+(?:\.\d+)?)", text, re.IGNORECASE)
    if m:
        return m.group(1)
    m = re.search(r"v(\d+\.\d+\.\d+(?:\.\d+)?)", text, re.IGNORECASE)
    if m:
        return m.group(1)
    m = re.search(r"(\d+\.\d+\.\d+(?:\.\d+)?)", text)
    if m:
        return m.group(1)
    return "0.1.0"


def select_upstream_asset(track: str, release: dict, asset_pattern: str | None) -> tuple[str, str]:
    assets = release.get("assets", [])
    zips = [a for a in assets if a["name"].lower().endswith(".zip")]
    if not zips:
        raise RuntimeError(f"No .zip assets found in release {release.get('tag_name')}")

    if asset_pattern:
        matched = [a for a in zips if fnmatch.fnmatch(a["name"], asset_pattern)]
        if not matched:
            names = ", ".join(a["name"] for a in zips)
            raise RuntimeError(f"No asset matched '{asset_pattern}'. Available: {names}")
        chosen = matched[0]
        return chosen["name"], chosen["browser_download_url"]

    if track == "modloader":
        candidates = [
            a for a in zips
            if a["name"].startswith("DoL-ModLoader-") and "polyfill" not in a["name"].lower()
        ]
        chosen = candidates[0] if candidates else zips[0]
        return chosen["name"], chosen["browser_download_url"]

    if track == "lyra":
        # Prefer the base non-polyfill Lyra zip (smallest DoL-*-Lyra-*.zip without extra graphics suffixes)
        non_polyfill = [
            a for a in zips
            if "lyra" in a["name"].lower() and "polyfill" not in a["name"].lower()
        ]
        if not non_polyfill:
            non_polyfill = zips
        # Base Lyra zip matches DoL-<ver>-Lyra-<ver>-<date>.zip and is always the smallest non-polyfill zip
        chosen = min(non_polyfill, key=lambda a: a.get("size", 1 << 60))
        return chosen["name"], chosen["browser_download_url"]

    return zips[0]["name"], zips[0]["browser_download_url"]


def safe_extract_zip(zip_path: Path, dest_dir: Path) -> None:
    dest_resolved = dest_dir.resolve()
    with zipfile.ZipFile(zip_path, "r") as zf:
        for member in zf.infolist():
            member_path = (dest_dir / member.filename).resolve()
            if member_path != dest_resolved and dest_resolved not in member_path.parents:
                raise RuntimeError(f"Unsafe path in zip archive: {member.filename}")
        zf.extractall(dest_dir)


def unwrap_single_root(root: Path) -> Path:
    entries = [p for p in root.iterdir() if p.name != "__MACOSX" and not p.name.startswith(".")]
    if len(entries) == 1 and entries[0].is_dir():
        return entries[0]
    return root


def pick_entry_html(root: Path) -> Path:
    htmls = sorted(
        [p for p in root.iterdir() if p.is_file() and p.suffix.lower() == ".html" and not p.name.startswith(".")],
        key=lambda p: p.name.lower(),
    )
    if not htmls:
        raise RuntimeError(f"No .html file found in {root}")

    for p in htmls:
        if p.name.lower() == "index.html":
            return p

    for p in htmls:
        low = p.name.lower()
        if low.endswith(".mod.html") and "polyfill" not in low:
            return p

    for p in htmls:
        if "polyfill" not in p.name.lower():
            return p

    return htmls[0]


def prepare_bundle(
    zip_path: Path,
    output_dir: Path,
    source: str,
    variant: str,
    upstream_tag: str,
    game_version: str | None,
    extra_mods: list[str],
) -> dict:
    with tempfile.TemporaryDirectory(prefix="dol-bundle-") as tmp:
        extract_dir = Path(tmp) / "extracted"
        extract_dir.mkdir(parents=True, exist_ok=True)
        safe_extract_zip(zip_path, extract_dir)
        game_root = unwrap_single_root(extract_dir)
        entry_html = pick_entry_html(game_root)

        if output_dir.exists():
            shutil.rmtree(output_dir)
        output_dir.mkdir(parents=True, exist_ok=True)

        # Copy entry HTML as index.html
        dest_html = output_dir / "index.html"
        shutil.copy2(entry_html, dest_html)

        # DoLModLoaderBuild injects a Chinese SugarCube l10n override (`<script id="i10n-sc2patch">`)
        # even on English builds, turning the Saves/Settings dialogs Chinese. Neutralize it on
        # non-Lyra tracks so SugarCube's built-in English l10nStrings remain intact.
        if variant.lower() != "lyra":
            html_text = dest_html.read_text(encoding="utf-8", errors="surrogateescape")
            patched_html, count = re.subn(
                r'<script\s+id=["\']i10n-sc2patch["\'][^>]*>[\s\S]*?</script>',
                '<script id="i10n-sc2patch" type="text/javascript">window.initI10n = function() {};</script>',
                html_text,
                count=1,
            )
            if count > 0:
                dest_html.write_text(patched_html, encoding="utf-8", errors="surrogateescape")
                print("Restored English SugarCube l10nStrings (neutralized i10n-sc2patch)", file=sys.stderr)

        # Copy all sibling assets except redundant HTML files (e.g. polyfill duplicates)
        for item in game_root.iterdir():
            if item.name == "__MACOSX" or item.name.startswith("."):
                continue
            if item == entry_html:
                continue
            if item.is_file() and item.suffix.lower() == ".html":
                # Drop redundant polyfill or duplicate HTML builds to keep the IPA lean
                continue
            dest = output_dir / item.name
            if item.is_dir():
                shutil.copytree(item, dest, dirs_exist_ok=True)
            else:
                shutil.copy2(item, dest)

        # Optional pre-bundled mods
        if extra_mods:
            bundled_mods_dir = output_dir / "bundled-mods"
            bundled_mods_dir.mkdir(parents=True, exist_ok=True)
            mod_list_path = output_dir / "modList.json"
            mod_list: list[str] = []
            if mod_list_path.exists():
                try:
                    existing = json.loads(mod_list_path.read_text(encoding="utf-8"))
                    if isinstance(existing, list):
                        mod_list.extend(str(x) for x in existing)
                except json.JSONDecodeError:
                    pass

            for mod_spec in extra_mods:
                if mod_spec.startswith("http://") or mod_spec.startswith("https://"):
                    mod_name = os.path.basename(mod_spec.split("?", 1)[0]) or "mod.zip"
                    if not mod_name.lower().endswith(".zip"):
                        mod_name += ".zip"
                    download_file(mod_spec, bundled_mods_dir / mod_name)
                else:
                    src = Path(mod_spec)
                    if not src.is_file():
                        raise RuntimeError(f"Extra mod not found: {mod_spec}")
                    mod_name = src.name
                    shutil.copy2(src, bundled_mods_dir / mod_name)
                rel = f"bundled-mods/{mod_name}"
                if rel not in mod_list:
                    mod_list.append(rel)

            mod_list_path.write_text(json.dumps(mod_list, indent=2) + "\n", encoding="utf-8")

        resolved_version = game_version or extract_game_version(f"{upstream_tag} {zip_path.name}")
        metadata = {
            "source": source,
            "variant": variant,
            "upstreamTag": upstream_tag,
            "gameVersion": resolved_version,
            "builtAt": dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "entryHTML": entry_html.name,
        }
        (output_dir / "bundle-info.json").write_text(
            json.dumps(metadata, indent=2) + "\n", encoding="utf-8"
        )
        return metadata


def main() -> int:
    parser = argparse.ArgumentParser(description="Prepare ios/GameBundle for DoL iOS")
    src_group = parser.add_mutually_exclusive_group(required=True)
    src_group.add_argument("--zip", type=Path, help="Path to local DoL/ModLoader/Lyra .zip")
    src_group.add_argument("--url", help="Direct URL to a DoL/ModLoader/Lyra .zip")
    src_group.add_argument("--upstream", choices=sorted(UPSTREAM_REPOS.keys()), help="Fetch latest release from upstream")

    parser.add_argument("--tag", help="Specific upstream release tag (defaults to latest)")
    parser.add_argument("--asset-pattern", help="Glob pattern to choose a specific zip asset from upstream release")
    parser.add_argument("--variant", default="standard", help="Variant label stored in bundle-info.json")
    parser.add_argument("--game-version", help="Override detected game version")
    parser.add_argument("--extra-mod", action="append", default=[], help="Extra .mod.zip path or URL to pre-bundle")
    parser.add_argument("--output", type=Path, default=Path("ios/GameBundle"), help="Output directory")
    parser.add_argument("--meta-out", type=Path, help="Optional path to write metadata JSON summary")

    args = parser.parse_args()

    with tempfile.TemporaryDirectory(prefix="dol-download-") as dl_tmp:
        dl_dir = Path(dl_tmp)
        if args.zip:
            zip_path = args.zip
            source = "local-zip"
            upstream_tag = args.tag or zip_path.stem
            variant = args.variant
        elif args.url:
            name = os.path.basename(args.url.split("?", 1)[0]) or "game.zip"
            zip_path = download_file(args.url, dl_dir / name)
            source = args.url
            upstream_tag = args.tag or Path(name).stem
            variant = args.variant
        else:
            repo = UPSTREAM_REPOS[args.upstream]
            api_url = (
                f"https://api.github.com/repos/{repo}/releases/tags/{args.tag}"
                if args.tag
                else f"https://api.github.com/repos/{repo}/releases/latest"
            )
            release = fetch_json(api_url)
            upstream_tag = release["tag_name"]
            asset_name, asset_url = select_upstream_asset(args.upstream, release, args.asset_pattern)
            print(f"Downloading {repo}@{upstream_tag} -> {asset_name}", file=sys.stderr)
            zip_path = download_file(asset_url, dl_dir / asset_name)
            source = repo
            variant = args.variant if args.variant != "standard" else args.upstream

        metadata = prepare_bundle(
            zip_path=zip_path,
            output_dir=args.output,
            source=source,
            variant=variant,
            upstream_tag=upstream_tag,
            game_version=args.game_version,
            extra_mods=args.extra_mod,
        )

    if args.meta_out:
        args.meta_out.parent.mkdir(parents=True, exist_ok=True)
        args.meta_out.write_text(json.dumps(metadata, indent=2) + "\n", encoding="utf-8")

    print(json.dumps(metadata, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
