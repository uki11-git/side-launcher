#!/usr/bin/env python3
"""MyClip 用のショートカット「Save Clipping 4」を作る(1本だけ)。

配布版 Clip で使っているショートカット(reference-save-clipping.plist)をそのまま土台にし、
アプリを指す3か所(バンドルID・チームID・アプリ名)だけを MyClip のものに置き換える。
通知のきっかけ、種類の判定、保存の手順は元のまま。
最初に「現在のアプリを取得」を足し、その名前を「コピー元のアプリ」(MyClip 1.8.1 以降)として渡す。
画像のときは、画像用のアクション(MyClip 1.9 以降)に渡す。

使い方:  python3 build_clip_shortcuts.py <チームID> [出力フォルダ]
チームIDは Apple Developer Program の登録完了後に決まる10桁の英数字。
出力は署名前のファイル。iPhone に入れる前に署名が必要。
"""
import copy, plistlib, sys, os, uuid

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

# 現在のアプリを取得 → 保存のアクションに名前を渡す。別のアプリへ移る前に取れるよう、いちばん先に行う
app_uuid, trigger_uuid = str(uuid.uuid4()).upper(), str(uuid.uuid4()).upper()
p["WFWorkflowActions"].insert(0, {"WFWorkflowActionIdentifier": "is.workflow.actions.getcurrentapp",
                                  "WFWorkflowActionParameters": {"UUID": app_uuid}})
save = next(a for a in p["WFWorkflowActions"] if a["WFWorkflowActionIdentifier"].endswith("SaveClippingIntent"))
save["WFWorkflowActionParameters"]["sourceApp"] = {
    "Value": {"string": "\ufffc", "attachmentsByRange": {"{0, 1}": {"Type": "ActionOutput", "OutputName": "Current App", "OutputUUID": app_uuid}}},
    "WFSerializationType": "WFTextTokenString"}

# 名前が空になるアプリ(Spark など)があるので、ID も渡す
save["WFWorkflowActionParameters"]["sourceAppID"] = {
    "Value": {"string": "\ufffc", "attachmentsByRange": {"{0, 1}": {"Type": "ActionOutput", "OutputName": "Current App", "OutputUUID": app_uuid,
        "Aggrandizements": [{"Type": "WFPropertyVariableAggrandizement", "PropertyName": "Bundle Identifier"}]}}},
    "WFSerializationType": "WFTextTokenString"}

# 種類が画像のときは、画像用のアクション(MyClip 1.9 以降)に渡す。種類の名前は iPhone の言語によって変わる
text_if = next(a for a in p["WFWorkflowActions"] if a["WFWorkflowActionIdentifier"] == "is.workflow.actions.conditional"
               and a["WFWorkflowActionParameters"]["WFControlFlowMode"] == 0)
group = str(uuid.uuid4()).upper()
image_if = copy.deepcopy(text_if)
image_if["WFWorkflowActionParameters"]["GroupingIdentifier"] = group
table = image_if["WFWorkflowActionParameters"]["WFConditions"]["Value"]
template = table["WFActionParameterFilterTemplates"][0]
table["WFActionParameterFilterTemplates"] = []
for name in ["Image", "画像", "イメージ", "Photo media", "写真メディア", "写真"]:
    condition = copy.deepcopy(template)
    condition["WFConditionalActionString"] = name
    table["WFActionParameterFilterTemplates"].append(condition)
save_image = copy.deepcopy(save)
save_image["WFWorkflowActionIdentifier"] = NEW_BUNDLE + ".SaveImageClippingIntent"
params = save_image["WFWorkflowActionParameters"]
del params["content"]
params["UUID"] = str(uuid.uuid4()).upper()
params["AppIntentDescriptor"]["AppIntentIdentifier"] = "SaveImageClippingIntent"
params["image"] = {"Value": {"Type": "Clipboard"}, "WFSerializationType": "WFTextTokenAttachment"}
p["WFWorkflowActions"] += [image_if, save_image, {"WFWorkflowActionIdentifier": "is.workflow.actions.conditional",
    "WFWorkflowActionParameters": {"WFControlFlowMode": 2, "GroupingIdentifier": group, "UUID": str(uuid.uuid4()).upper()}}]

# 書式付きの文字は、そのまま渡すと見出しに「# 」、太字に「**」が付く。HTML にして一緒に渡し、MyClip(1.9.1 以降)が文字だけを取り出す。
# 元の分かれ道から書式付きの分を抜き、別の分かれ道にする
def names(a, keep):
    t = a["WFWorkflowActionParameters"]["WFConditions"]["Value"]
    t["WFActionParameterFilterTemplates"] = [c for c in t["WFActionParameterFilterTemplates"] if keep(c["WFConditionalActionString"])]
rich = ["Rich Text", "リッチテキスト"]
new = lambda: str(uuid.uuid4()).upper()
rich_group = new()
rich_if = copy.deepcopy(text_if)
rich_if["WFWorkflowActionParameters"]["GroupingIdentifier"] = rich_group
names(rich_if, lambda n: n in rich)
names(text_if, lambda n: n not in rich)
html = {"WFWorkflowActionIdentifier": "is.workflow.actions.gethtmlfromrichtext", "WFWorkflowActionParameters": {
    "UUID": new(), "WFInput": {"Value": {"Type": "Clipboard"}, "WFSerializationType": "WFTextTokenAttachment"}}}
# 「テキスト」に入れて、ただの文字にしてから渡す
html_text = {"WFWorkflowActionIdentifier": "is.workflow.actions.gettext", "WFWorkflowActionParameters": {"UUID": new(), "WFTextActionText": {
    "Value": {"string": "HTML:\ufffc", "attachmentsByRange": {"{5, 1}": {"Type": "ActionOutput", "OutputName": "HTML from Rich Text", "OutputUUID": html["WFWorkflowActionParameters"]["UUID"]}}},
    "WFSerializationType": "WFTextTokenString"}}}
save_rich = copy.deepcopy(save)
save_rich["WFWorkflowActionParameters"]["UUID"] = new()
save_rich["WFWorkflowActionParameters"]["html"] = {
    "Value": {"string": "\ufffc", "attachmentsByRange": {"{0, 1}": {"Type": "ActionOutput", "OutputName": "Text", "OutputUUID": html_text["WFWorkflowActionParameters"]["UUID"]}}},
    "WFSerializationType": "WFTextTokenString"}
p["WFWorkflowActions"] += [rich_if, html, html_text, save_rich, {"WFWorkflowActionIdentifier": "is.workflow.actions.conditional",
    "WFWorkflowActionParameters": {"WFControlFlowMode": 2, "GroupingIdentifier": rich_group, "UUID": new()}}]

# 追加するときに、オートメーションをオンにするか尋ねる
p["WFWorkflowTriggers"][0]["WFTriggerUUID"] = trigger_uuid
p["WFWorkflowImportQuestions"] = [{"Category": "Trigger", "ParameterKey": "__enabled__", "TriggerUUID": trigger_uuid,
                                   "Text": "オンにしてください。コピーするたびに、MyClipへ保存します。"}]
os.makedirs(OUT, exist_ok=True)
plistlib.dump(p, open(os.path.join(OUT, "Save Clipping 4.shortcut"), "wb"), fmt=plistlib.FMT_BINARY)
print("ok", TEAM)
