#!/usr/bin/env python3
"""Lightweight local frecency + query-prefix learning store for Bioshock Menu.

Zero background daemon, zero persistent RAM — invoked on-demand only on menu
startup/open (load) and app launch (record), exiting in a few milliseconds.
Stores private user state in ~/.local/state/bioshock/menu-frecency.json (0600).

Commands:
  frecency.py load
  frecency.py record <app_key> [query] [weight]
  frecency.py reset
"""

import json
import math
import os
import sys
import tempfile
import time

HALF_LIFE_SECONDS = 10.0 * 86400.0  # 10-day exponential decay half-life
DECAY_LAMBDA = math.log(2.0) / HALF_LIFE_SECONDS
MIN_KEEP_SCORE = 0.05
MAX_APPS = 200
MAX_PREFIXES = 250
MAX_APPS_PER_PREFIX = 10


def state_path() -> str:
    base = os.environ.get("XDG_STATE_HOME") or os.path.join(
        os.path.expanduser("~"), ".local", "state"
    )
    return os.path.join(base, "bioshock", "menu-frecency.json")


def decayed(score: float, last_ts: float, now_ts: float) -> float:
    dt = max(0.0, now_ts - last_ts)
    return float(score) * math.exp(-DECAY_LAMBDA * dt)


def load_raw(path: str) -> dict:
    try:
        with open(path, "r", encoding="utf-8") as fh:
            data = json.load(fh)
        if isinstance(data, dict):
            return {
                "version": 1,
                "apps": data.get("apps") if isinstance(data.get("apps"), dict) else {},
                "prefixes": data.get("prefixes")
                if isinstance(data.get("prefixes"), dict)
                else {},
            }
    except (OSError, ValueError, TypeError):
        pass
    return {"version": 1, "apps": {}, "prefixes": {}}


def save_atomic(path: str, data: dict) -> None:
    parent = os.path.dirname(path)
    os.makedirs(parent, mode=0o700, exist_ok=True)
    fd, tmp_path = tempfile.mkstemp(prefix=".frecency.", dir=parent)
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump(data, fh, separators=(",", ":"))
        os.replace(tmp_path, path)
    except Exception:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass
        raise


def build_decayed_view(raw: dict, now_ts: float) -> dict:
    apps_out = {}
    for app_key, entry in raw["apps"].items():
        if not isinstance(entry, dict):
            continue
        sc = decayed(
            float(entry.get("score", 0.0)), float(entry.get("last", now_ts)), now_ts
        )
        if sc >= MIN_KEEP_SCORE:
            apps_out[app_key] = round(sc, 4)

    prefixes_out = {}
    for pfx, mapping in raw["prefixes"].items():
        if not isinstance(mapping, dict):
            continue
        sub = {}
        for app_key, entry in mapping.items():
            if not isinstance(entry, dict):
                continue
            sc = decayed(
                float(entry.get("score", 0.0)), float(entry.get("last", now_ts)), now_ts
            )
            if sc >= MIN_KEEP_SCORE:
                sub[app_key] = round(sc, 4)
        if sub:
            prefixes_out[pfx] = sub

    return {"ok": True, "apps": apps_out, "prefixes": prefixes_out}


def prune_raw(raw: dict, now_ts: float) -> dict:
    # Prune stale apps & cap size
    scored_apps = []
    for app_key, entry in raw["apps"].items():
        if not isinstance(entry, dict):
            continue
        sc = decayed(
            float(entry.get("score", 0.0)), float(entry.get("last", now_ts)), now_ts
        )
        if sc >= MIN_KEEP_SCORE:
            scored_apps.append((sc, app_key, entry))
    scored_apps.sort(reverse=True)
    raw["apps"] = {k: e for _, k, e in scored_apps[:MAX_APPS]}

    # Prune stale prefixes & cap size
    scored_prefixes = []
    for pfx, mapping in raw["prefixes"].items():
        if not isinstance(mapping, dict):
            continue
        sub = []
        for app_key, entry in mapping.items():
            if not isinstance(entry, dict):
                continue
            sc = decayed(
                float(entry.get("score", 0.0)), float(entry.get("last", now_ts)), now_ts
            )
            if sc >= MIN_KEEP_SCORE:
                sub.append((sc, app_key, entry))
        if sub:
            sub.sort(reverse=True)
            top_sc = sub[0][0]
            scored_prefixes.append(
                (top_sc, pfx, {k: e for _, k, e in sub[:MAX_APPS_PER_PREFIX]})
            )
    scored_prefixes.sort(reverse=True)
    raw["prefixes"] = {p: m for _, p, m in scored_prefixes[:MAX_PREFIXES]}
    return raw


def cmd_load(path: str) -> None:
    now_ts = time.time()
    raw = load_raw(path)
    print(json.dumps(build_decayed_view(raw, now_ts), separators=(",", ":")))


def cmd_record(path: str, app_key: str, query: str, weight: float) -> None:
    now_ts = time.time()
    raw = load_raw(path)

    key = app_key.strip().lower()
    if key:
        prev = raw["apps"].get(key)
        prev_sc = (
            decayed(float(prev.get("score", 0.0)), float(prev.get("last", now_ts)), now_ts)
            if isinstance(prev, dict)
            else 0.0
        )
        raw["apps"][key] = {"score": round(prev_sc + weight, 4), "last": now_ts}

        q = " ".join(query.strip().lower().split())
        if q:
            max_len = min(len(q), 8)
            for n in range(1, max_len + 1):
                pfx = q[:n]
                # Full typed query gets full weight; shorter prefixes get proportional weight
                pfx_boost = weight if n == max_len else (weight * 0.55)
                bucket = raw["prefixes"].setdefault(pfx, {})
                prev_p = bucket.get(key)
                prev_ps = (
                    decayed(
                        float(prev_p.get("score", 0.0)),
                        float(prev_p.get("last", now_ts)),
                        now_ts,
                    )
                    if isinstance(prev_p, dict)
                    else 0.0
                )
                bucket[key] = {"score": round(prev_ps + pfx_boost, 4), "last": now_ts}

        raw = prune_raw(raw, now_ts)
        save_atomic(path, raw)

    print(json.dumps(build_decayed_view(raw, now_ts), separators=(",", ":")))


def cmd_reset(path: str) -> None:
    try:
        os.unlink(path)
    except OSError:
        pass
    print('{"ok":true,"apps":{},"prefixes":{}}')


def main() -> int:
    path = state_path()
    subcmd = sys.argv[1] if len(sys.argv) > 1 else "load"

    if subcmd == "load":
        cmd_load(path)
        return 0
    if subcmd == "record":
        app_key = sys.argv[2] if len(sys.argv) > 2 else ""
        query = sys.argv[3] if len(sys.argv) > 3 else ""
        try:
            weight = float(sys.argv[4]) if len(sys.argv) > 4 else 1.0
        except ValueError:
            weight = 1.0
        weight = max(0.05, min(5.0, weight))
        cmd_record(path, app_key, query, weight)
        return 0
    if subcmd == "reset":
        cmd_reset(path)
        return 0

    print('{"ok":false,"error":"unknown subcommand"}')
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
