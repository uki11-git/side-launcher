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

- `Clip/AppDelegate.swift` の末尾に `SaveClippingIntent` を追加。ショートカットから渡された内容(テキスト・URL・画像)を履歴に保存する。直前と同じ内容は保存しない。
- `ClipKit/Database/DatabaseManager.swift` の `savePasteboard` を2つに分け、保存部分を `save(itemProvider:location:completionHandler:)` として共用にした。元の動きは変えていない。
- ショートカット側のファイルは `shortcuts/build_clip_shortcuts.py` で作る(1本。手動でも実行でき、通知をきっかけにした自動保存のオートメーションも含む)。チームIDが要るので、Developer Program の登録完了後に作って署名する。
