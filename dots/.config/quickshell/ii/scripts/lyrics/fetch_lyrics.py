#!/usr/bin/env python3
import hashlib
import json
import os
import re
import sys
import urllib.parse
import urllib.request
from pathlib import Path

CACHE_DIR = Path.home() / ".cache" / "quickshell" / "lyrics"
USER_AGENT = "QuickshellDesktopLyrics/1.0 (https://github.com/end-4/dots-hyprland)"
LRC_TIME_RE = re.compile(r"\[(\d{1,3}):(\d{2})(?:\.(\d{1,3}))?\]")


def clean_title(text: str) -> str:
    if not text:
        return ""
    # Strip common YouTube/Spotify clutter like "(Official Video)", "[Lyrics]", "- Remastered"
    cleaned = re.sub(
        r"\s*[\(\[](?:official\s*(?:music\s*)?(?:video|audio|visualizer|lyric\s*video)?|lyrics?|audio|hd|4k|hq|mv|remaster(?:ed)?(?:\s*\d{4})?|explicit|clean|version)[\)\]]",
        "",
        text,
        flags=re.IGNORECASE,
    )
    cleaned = re.sub(r"\s*[-–—]\s*remaster(?:ed)?(?:\s*\d{4})?.*$", "", cleaned, flags=re.IGNORECASE)
    return re.sub(r"\s+", " ", cleaned).strip()


def clean_artist(text: str) -> str:
    if not text:
        return ""
    # Take primary artist if multiple are joined by comma/feat
    cleaned = re.split(r"\s+(?:feat\.?|ft\.?|x|&)\s+", text, maxsplit=1, flags=re.IGNORECASE)[0]
    cleaned = re.sub(r"\s*-\s*Topic$", "", cleaned, flags=re.IGNORECASE)
    return cleaned.strip()


def parse_lrc(lrc_text: str):
    entries = []
    for raw_line in lrc_text.splitlines():
        raw_line = raw_line.strip()
        if not raw_line:
            continue
        matches = list(LRC_TIME_RE.finditer(raw_line))
        if not matches:
            continue
        lyric_text = LRC_TIME_RE.sub("", raw_line).strip()
        if not lyric_text:
            lyric_text = "♪"
        for m in matches:
            minutes = int(m.group(1))
            seconds = int(m.group(2))
            frac_str = m.group(3) or "0"
            frac = int(frac_str) / (10 ** len(frac_str))
            timestamp = minutes * 60.0 + seconds + frac
            entries.append({"time": round(timestamp, 3), "text": lyric_text})
    entries.sort(key=lambda item: item["time"])
    return entries


def parse_plain(plain_text: str):
    lines = []
    for raw_line in plain_text.splitlines():
        text = raw_line.strip()
        if text:
            lines.append({"time": -1, "text": text})
    return lines


def http_get_json(url: str, timeout: float = 6.0):
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


def normalize_result(data: dict):
    if not isinstance(data, dict):
        return None
    if data.get("instrumental"):
        return {"status": "instrumental", "synced": False, "lines": []}
    synced = data.get("syncedLyrics") or ""
    if synced.strip():
        lines = parse_lrc(synced)
        if lines:
            return {"status": "synced", "synced": True, "lines": lines}
    plain = data.get("plainLyrics") or ""
    if plain.strip():
        lines = parse_plain(plain)
        if lines:
            return {"status": "plain", "synced": False, "lines": lines}
    return None


def pick_best_search_match(results: list, duration: float):
    if not isinstance(results, list) or not results:
        return None
    best = None
    best_score = -10**9
    for item in results:
        if not isinstance(item, dict):
            continue
        has_synced = bool((item.get("syncedLyrics") or "").strip())
        has_plain = bool((item.get("plainLyrics") or "").strip())
        is_inst = bool(item.get("instrumental"))
        if not (has_synced or has_plain or is_inst):
            continue
        score = 0
        if has_synced:
            score += 100
        elif has_plain:
            score += 40
        item_dur = item.get("duration") or 0
        if duration > 0 and item_dur > 0:
            diff = abs(item_dur - duration)
            if diff <= 3:
                score += 50
            elif diff <= 8:
                score += 25
            elif diff > 30:
                score -= 40
            else:
                score -= int(diff)
        if score > best_score:
            best_score = score
            best = item
    return normalize_result(best) if best else None


def main():
    if len(sys.argv) < 3:
        print(json.dumps({"status": "not_found", "synced": False, "lines": []}))
        return

    raw_title = sys.argv[1].strip()
    raw_artist = sys.argv[2].strip()
    raw_album = sys.argv[3].strip() if len(sys.argv) > 3 else ""
    try:
        duration = float(sys.argv[4]) if len(sys.argv) > 4 and sys.argv[4] else 0.0
    except ValueError:
        duration = 0.0

    title = clean_title(raw_title)
    artist = clean_artist(raw_artist)

    if not title or title.lower() in ("unknown title",):
        print(json.dumps({"status": "not_found", "synced": False, "lines": []}))
        return

    cache_key = hashlib.sha256(
        f"{title.lower()}|{artist.lower()}|{round(duration)}".encode("utf-8")
    ).hexdigest()[:24]
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    cache_file = CACHE_DIR / f"{cache_key}.json"

    if cache_file.exists():
        try:
            cached = json.loads(cache_file.read_text(encoding="utf-8"))
            if cached.get("status") != "not_found":
                print(json.dumps(cached, ensure_ascii=False))
                return
        except Exception:
            pass

    result = None

    # 1. Exact match lookup on LRCLIB
    if artist and artist.lower() not in ("unknown artist",):
        params = {"track_name": title, "artist_name": artist}
        if raw_album and raw_album.lower() not in ("unknown album",):
            params["album_name"] = raw_album
        if duration > 0:
            params["duration"] = str(int(round(duration)))
        try:
            url = f"https://lrclib.net/api/get?{urllib.parse.urlencode(params)}"
            result = normalize_result(http_get_json(url))
        except Exception:
            pass

    # 2. Search fallback with artist + title
    if not result:
        query = f"{artist} {title}".strip() if artist and artist.lower() != "unknown artist" else title
        try:
            url = f"https://lrclib.net/api/search?{urllib.parse.urlencode({'q': query})}"
            result = pick_best_search_match(http_get_json(url), duration)
        except Exception:
            pass

    # 3. Title-only fallback (useful for browser/YouTube titles where artist is messy)
    if not result and artist:
        try:
            url = f"https://lrclib.net/api/search?{urllib.parse.urlencode({'track_name': title})}"
            result = pick_best_search_match(http_get_json(url), duration)
        except Exception:
            pass

    if not result:
        result = {"status": "not_found", "synced": False, "lines": []}
    else:
        try:
            cache_file.write_text(json.dumps(result, ensure_ascii=False), encoding="utf-8")
        except Exception:
            pass

    print(json.dumps(result, ensure_ascii=False))


if __name__ == "__main__":
    main()
