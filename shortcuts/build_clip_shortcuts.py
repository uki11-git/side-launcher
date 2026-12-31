#!/usr/bin/env python3
"""MyClip 用のショートカット「Save Clipping」を作る(1本だけ)。

クリップボードを取得 → MyClip に保存。手動でも実行でき、MyClip の
「Clipboard Changed」通知をきっかけにした自動保存のオートメーションも含む。

使い方:  python3 build_clip_shortcuts.py <チームID> [出力フォルダ]
チームIDは Apple Developer Program の登録完了後に決まる10桁の英数字。
出力は署名前のファイル。iPhone に入れる前に署名が必要。
"""
import plistlib, sys, uuid, os

TEAM = sys.argv[1] if len(sys.argv) > 1 else "0000000000"
OUT = sys.argv[2] if len(sys.argv) > 2 else "out"
BUNDLE = "com.uki11.clip"
APP_NAME = "MyClip"
INTENT = "SaveClippingIntent"

def uid(): return str(uuid.uuid4()).upper()

def actions(comment=None):
    clip = uid()
    a = []
    if comment:
        a.append({"WFWorkflowActionIdentifier": "is.workflow.actions.comment",
                  "WFWorkflowActionParameters": {"WFCommentActionText": comment}})
    a.append({"WFWorkflowActionIdentifier": "is.workflow.actions.getclipboard",
              "WFWorkflowActionParameters": {"UUID": clip}})
    a.append({"WFWorkflowActionIdentifier": f"{BUNDLE}.{INTENT}",
              "WFWorkflowActionParameters": {
                  "UUID": uid(),
                  "AppIntentDescriptor": {"TeamIdentifier": TEAM, "BundleIdentifier": BUNDLE,
                                          "Name": APP_NAME, "AppIntentIdentifier": INTENT},
                  "content": {"Value": {"OutputName": "クリップボード", "OutputUUID": clip, "Type": "ActionOutput"},
                              "WFSerializationType": "WFTextTokenAttachment"}}})
    return a

def base(acts, glyph):
    return {
        "WFWorkflowMinimumClientVersionString": "900", "WFWorkflowMinimumClientVersion": 900,
        "WFWorkflowClientVersion": "5206.0.6.502",
        "WFWorkflowIcon": {"WFWorkflowIconStartColor": 463140863, "WFWorkflowIconGlyphNumber": glyph},
        "WFWorkflowOutputContentItemClasses": [], "WFWorkflowHasOutputFallback": False,
        "WFWorkflowInputContentItemClasses": [], "WFWorkflowTypes": [],
        "WFWorkflowImportQuestions": [], "WFQuickActionSurfaces": [],
        "WFWorkflowHasShortcutInputVariables": False, "WFWorkflowActions": acts,
    }

os.makedirs(OUT, exist_ok=True)

trig = uid()
auto = base(actions(
    "MyClip の自動保存。\n"
    "1. このテキストの上にある通知のオートメーションをオンにし、「すぐに実行」を選んでください。\n"
    "2. このショートカットを一回実行して、クリップボードの読み取りと MyClip へのアクセスを許可してください。"), 61465)
auto["WFWorkflowTriggers"] = [{
    "WFTriggerIdentifier": "WFNotificationTrigger", "WFTriggerUUID": trig,
    "WFTriggerSerializedParameters": {
        "SelectedApps": {"BundleIdentifier": BUNDLE, "Name": APP_NAME, "TeamIdentifier": TEAM},
        "Conditions": {"Value": {"WFContentPredicateBoundedDate": False,
                                 "WFActionParameterFilterPrefix": 1,
                                 "WFActionParameterFilterTemplates": []},
                       "WFSerializationType": "WFContentPredicateTableTemplate"}}}]
auto["WFWorkflowImportQuestions"] = [{
    "ParameterKey": "__enabled__", "Category": "Trigger", "TriggerUUID": trig,
    "Text": "このオートメーションをオンにしてください。追加した後、ショートカットを一回実行して MyClip へのアクセスを許可してください。"}]
plistlib.dump(auto, open(os.path.join(OUT, "Save Clipping.shortcut"), "wb"), fmt=plistlib.FMT_BINARY)
print("ok", TEAM, os.listdir(OUT))
