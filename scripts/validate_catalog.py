#!/usr/bin/env python3
"""Validate catalog/mods.json against live GitHub Releases and verify each .mod.zip contains valid boot.json."""

from __future__ import annotations

import argparse
import io
import json
import os
import re
import sys
import urllib.error
import urllib.request
import zipfile
from pathlib import Path

USER_AGENT = "OpenAI File Downloader, XaiImageApiFetch/1.0"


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
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.loads(resp.read().decode("utf-8"))


def download_bytes(url: str, max_bytes: int = 35 * 1024 * 1024) -> bytes:
    req = urllib.request.Request(url, headers=http_headers())
    with urllib.request.urlopen(req, timeout=120) as resp:
        data = resp.read(max_bytes + 1)
        if len(data) > max_bytes:
            raise RuntimeError(f"Archive exceeds safety check cap ({max_bytes} bytes)")
        return data


def inspect_boot_json(zip_bytes: bytes) -> tuple[bool, str]:
    with zipfile.ZipFile(io.BytesIO(zip_bytes), "r") as zf:
        boot_members = [n for n in zf.namelist() if n.lower() == "boot.json" or n.lower().endswith("/boot.json")]
        if not boot_members:
            return False, "missing boot.json"
        boot_members.sort(key=len)
        raw = zf.read(boot_members[0])
        obj = json.loads(raw.decode("utf-8-sig"))
        name = obj.get("name") or "?"
        ver = obj.get("version") or "?"
        return True, f"{name} v{ver}"


def check_item(item: dict, download_verify: bool) -> dict:
    mod_id = item.get("id", "?")
    repo = item.get("githubRepo")
    pattern = item.get("assetRegex") or r"\.zip$"
    res = {
        "id": mod_id,
        "name": item.get("name", mod_id),
        "repo": repo or item.get("directURL", ""),
        "tag": "-",
        "asset": "-",
        "boot": "-",
        "ok": False,
        "error": "",
    }
    try:
        if repo:
            rel = fetch_json(f"https://api.github.com/repos/{repo}/releases/latest")
            res["tag"] = rel.get("tag_name", "?")
            zips = [a for a in rel.get("assets", []) if a["name"].lower().endswith(".zip")]
            if not zips:
                res["error"] = "no .zip assets in latest release"
                return res
            rx = re.compile(pattern, re.IGNORECASE)
            matched = [a for a in zips if rx.search(a["name"])]
            if not matched:
                res["error"] = f"assetRegex '{pattern}' matched none of {[a['name'] for a in zips]}"
                return res
            chosen = matched[0]
            res["asset"] = f"{chosen['name']} ({chosen['size']} B)"
            download_url = chosen["browser_download_url"]
        elif item.get("directURL"):
            download_url = item["directURL"]
            res["asset"] = os.path.basename(download_url)
        else:
            res["error"] = "no githubRepo or directURL"
            return res

        if download_verify:
            blob = download_bytes(download_url)
            valid, info = inspect_boot_json(blob)
            res["boot"] = info
            if not valid:
                res["error"] = info
                return res
        else:
            res["boot"] = "skipped"

        res["ok"] = True
        return res
    except urllib.error.HTTPError as err:
        res["error"] = f"HTTP {err.code}"
        return res
    except Exception as err:
        res["error"] = str(err)
        return res


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate catalog/mods.json against upstream releases")
    parser.add_argument("--catalog", type=Path, default=Path("catalog/mods.json"))
    parser.add_argument("--no-download", action="store_true", help="Skip downloading archives to verify boot.json")
    parser.add_argument("--markdown-out", type=Path, help="Optional path to write Markdown summary table")
    args = parser.parse_args()

    doc = json.loads(args.catalog.read_text(encoding="utf-8"))
    mods = doc.get("mods", [])
    results = [check_item(m, download_verify=not args.no_download) for m in mods]

    lines = [
        "### Mod Catalog Health Report",
        "",
        "| Status | Mod | Upstream | Latest Tag | Matched Asset | `boot.json` |",
        "|---|---|---|---|---|---|",
    ]
    failures = 0
    for r in results:
        status = "✅" if r["ok"] else f"❌ {r['error']}"
        if not r["ok"]:
            failures += 1
        lines.append(f"| {status} | {r['name']} | `{r['repo']}` | `{r['tag']}` | `{r['asset']}` | {r['boot']} |")

    report = "\n".join(lines) + "\n"
    print(report)
    if args.markdown_out:
        args.markdown_out.write_text(report, encoding="utf-8")

    summary_path = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary_path:
        with open(summary_path, "a", encoding="utf-8") as fh:
            fh.write(report)

    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main())
