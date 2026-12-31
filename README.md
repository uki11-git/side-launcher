# side-launcher

iPhone Duo 向けの自分用アプリの置き場です。

- `apps/SideLauncher` … サイドボタンから呼び出すランチャー（いまは通し確認用の最小アプリ）
- `apps/DuoCalendar` … カレンダーアプリ。Scriptable 版の画面（`Resources/calendar.html`）をそのまま使い、予定の読み書きだけをアプリ側（`Sources/`）で行う

## ビルドのしくみ

- コードを更新すると、GitHub Actions がクラウド上の Mac で自動的にビルドします。
- アプリごとに ipa（署名なし）ができ、Actions の実行結果ページの「Artifacts」に並びます。
- 今後、署名して TestFlight に送る設定を足す予定です。

## 構成

- `apps/<アプリ名>/project.yml` … アプリの設定（XcodeGen 用）
- `apps/<アプリ名>/Sources/` … アプリのコード
- `.github/workflows/build.yml` … 自動ビルドの設定
