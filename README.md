# side-launcher

iPhone Duo 向けの自分用アプリ（サイドボタンから呼び出すランチャー）の置き場です。

## ビルドのしくみ

- コードを更新すると、GitHub Actions がクラウド上の Mac で自動的にビルドします。
- できあがった `SideLauncher.ipa`（署名なし）は、Actions の実行結果ページの「Artifacts」からダウンロードできます。
- ダウンロードした ipa は、Windows のインストール用ソフトで署名して iPhone に入れます。

## 構成

- `project.yml` … アプリの設定（XcodeGen 用）
- `Sources/` … アプリのコード
- `.github/workflows/build.yml` … 自動ビルドの設定
