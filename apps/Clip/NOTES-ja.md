# このフォルダについて

Riley Testut さんが公開している Clip（https://github.com/rileytestut/Clip 、Unlicense）のソースを、自分用に取り込んだものです。

## 元のソースから変えたところ

- アプリの ID を `com.rileytestut.Clip` から `com.uki11.clip` に変更（アプリ本体、キーボード、通知の拡張、共有フォルダの ID、内部の通知名）
- 表示名を `MyClip`、URL スキームを `myclip://` に変更（元の Clip と同時に入れても区別できるようにするため）
- 署名に使うチームの指定を空に（自分のものを、ビルドのときに指定する）

## 取り込んでいないもの

- `Dependencies/Roxas` は、元のソースと同じく別のリポジトリへの参照（サブモジュール）のままです。中身はこのリポジトリに含めていません。
