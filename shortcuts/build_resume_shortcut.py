#!/usr/bin/env python3
"""MyClip 用のショートカット「Resume MyClip」を作る。

MyClip の「MyClipが止まっています」の通知をきっかけに、アクション「見張りを再開」
(ResumeMonitoringIntent、版 1.5.5 以降)を実行する。オートメーションもファイルに含む。

使い方:  python3 build_resume_shortcut.py <チームID> [出力フォルダ]
出力は署名前のファイル。iPhone に入れる前に署名が必要。
"""
import os, plistlib, sys, uuid

TEAM = sys.argv[1]
OUT = sys.argv[2] if len(sys.argv) > 2 else "out"
BUNDLE, NAME, INTENT = "com.uki11.clip", "MyClip", "ResumeMonitoringIntent"
TITLE = "MyClipが止まっています"  # ApplicationMonitor.swift の通知のタイトルと同じにする

here = os.path.dirname(os.path.abspath(__file__))
p = plistlib.load(open(os.path.join(here, "reference-save-clipping.plist"), "rb"))
uid = lambda: str(uuid.uuid4()).upper()

trigger = p["WFWorkflowTriggers"][0]
trigger["WFTriggerUUID"] = uid()
params = trigger["WFTriggerSerializedParameters"]
params["SelectedApps"] = {"BundleIdentifier": BUNDLE, "Name": NAME, "TeamIdentifier": TEAM}
params["Conditions"]["Value"]["WFActionParameterFilterTemplates"][0]["Values"]["Title"] = TITLE

p["WFWorkflowActions"] = [{
    "WFWorkflowActionIdentifier": f"{BUNDLE}.{INTENT}",
    "WFWorkflowActionParameters": {
        "UUID": uid(),
        "AppIntentDescriptor": {"TeamIdentifier": TEAM, "BundleIdentifier": BUNDLE,
                                "AppIntentIdentifier": INTENT, "Name": NAME},
    },
}]
p["WFWorkflowInputContentItemClasses"] = []

os.makedirs(OUT, exist_ok=True)
plistlib.dump(p, open(os.path.join(OUT, "Resume MyClip.shortcut"), "wb"), fmt=plistlib.FMT_BINARY)
