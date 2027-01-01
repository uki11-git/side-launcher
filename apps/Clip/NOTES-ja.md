# このフォルダについて

Riley Testut さんが公開している Clip（https://github.com/rileytestut/Clip 、Unlicense）のソースを、自分用に取り込んだものです。

## 元のソースから変えたところ

- アプリの ID を `com.rileytestut.Clip` から `com.uki11.clip` に変更（アプリ本体、キーボード、通知の拡張、共有フォルダの ID、内部の通知名）
- 表示名を `MyClip`、URL スキームを `myclip://` に変更（元の Clip と同時に入れても区別できるようにするため）
- 署名に使うチームの指定を空に（自分のものを、ビルドのときに指定する）

## 取り込んでいないもの

- `Dependencies/Roxas` は、元のソースと同じく別のリポジトリへの参照（サブモジュール）のままです。中身はこのリポジトリに含めていません。

## 追加した機能: 「クリッピングを保存」(ショートカット用)

公開ソースには無いので新しく書いた部分。

- `Clip/AppDelegate.swift` の末尾に `SaveClippingIntent` を追加。配布版 Clip のショートカットと同じ形(引数 `content` はテキスト)で、渡されたテキスト・URL を履歴に保存する。直前と同じ内容は保存しない。
- `ClipKit/Database/DatabaseManager.swift` の `savePasteboard` を2つに分け、保存部分を `save(itemProvider:location:completionHandler:)` として共用にした。元の動きは変えていない。
- ショートカットは `shortcuts/build_clip_shortcuts.py` で作る。配布版で使っているショートカット(`shortcuts/reference-save-clipping.plist`)を土台に、アプリを指す箇所だけを置き換える。チームIDが要るので、Developer Program の登録完了後に作って署名する。

## 署名のために外した権限

- `Clip/Clip.entitlements` から `inter-app-audio` を外した。Apple が廃止した古い権限で、今は識別子に付けられず、署名のときに食い違いの原因になる。Clip の機能(コピーの検知、保存、キーボード)では使っていない。

## 実機で見つかった表示の不具合への対処(2027-01-01)

- 症状: ショートカット経由の自動保存は動くが、アプリを開くと各行が「Text」だけで中身が出ず、「No Clippings」も重なって出る。行を押して Copy すると、正しい文字が貼り付けられる(保存は正しい)。
- 対処: `HistoryViewController.willEnterForeground` で、保存先からの読み直し・行の高さの再計算・一覧の描き直しを行うようにした。
- 原因は特定できていない(裏で保存された行が、不完全な状態のまま一覧に入ったという推測)。
- 追記(同日): 終了して開き直しても直らなかったので、上の推測は外れ。空の行は、書式付きの文字(リッチテキスト)として保存された項目で、表示用の変換が nil になっている可能性が高い。`PasteboardItemRepresentation.attributedStringValue` の種類判定を UTType に置き換え、一覧では書式なしの文字に切り替えて表示するようにした。

## 自分用に足した操作(2027-01-01)

`Clip/History/HistoryViewController.swift` に追加。元のコードには無い。

- 行を押すと、メニューを出さずにすぐコピーする(見出しが1秒だけ「コピーしました」に変わる)
- 右上に選択ボタン(丸にチェック)。押すと各行の左に選択の丸が出て、選んだものをまとめて削除できる。「すべて選択」もある
- 行の長押しで、これまでのメニュー(Copy・Delete・Share)を出す
- 追記(同日、録画から判明): 上の2つの推測(裏での保存、書式付きの文字)はどちらも外れ。空に見えるのは改行を含まない1行の文字だけで、複数行の文字も最後の1行が欠けていた。原因は行の高さの計算違い(見本のセルと、表の中のセルの余白の差)。高さの計算を iOS の自動計算に切り替えた。
