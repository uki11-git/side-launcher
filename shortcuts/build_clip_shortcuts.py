#!/usr/bin/env python3
"""MyClip 用のショートカット「Save Clipping」を作る(1本だけ)。

配布版 Clip で使っているショートカット(reference-save-clipping.plist)をそのまま土台にし、
アプリを指す3か所(バンドルID・チームID・アプリ名)だけを MyClip のものに置き換える。
通知のきっかけ、種類の判定、保存の手順は元のまま。

使い方:  python3 build_clip_shortcuts.py <チームID> [出力フォルダ]
チームIDは Apple Developer Program の登録完了後に決まる10桁の英数字。
出力は署名前のファイル。iPhone に入れる前に署名が必要。
"""
import plistlib, sys, os

TEAM = sys.argv[1] if len(sys.argv) > 1 else "0000000000"
OUT = sys.argv[2] if len(sys.argv) > 2 else "out"
OLD_BUNDLE, NEW_BUNDLE = "com.rileytestut.Clip.Beta", "com.uki11.clip"
OLD_TEAM, OLD_NAME, NEW_NAME = "6XVY5G3U44", "Clip", "MyClip"

here = os.path.dirname(os.path.abspath(__file__))
p = plistlib.load(open(os.path.join(here, "reference-save-clipping.plist"), "rb"))

def fix(o):
    if isinstance(o, dict):
        out = {k: fix(v) for k, v in o.items()}
        if out.get("BundleIdentifier") == NEW_BUNDLE and out.get("Name") == OLD_NAME:
            out["Name"] = NEW_NAME
        return out
    if isinstance(o, list): return [fix(v) for v in o]
    if isinstance(o, str):
        if o == OLD_TEAM: return TEAM
        return o.replace(OLD_BUNDLE, NEW_BUNDLE)
    return o

p = fix(p)
os.makedirs(OUT, exist_ok=True)
plistlib.dump(p, open(os.path.join(OUT, "Save Clipping.shortcut"), "wb"), fmt=plistlib.FMT_BINARY)
print("ok", TEAM)
