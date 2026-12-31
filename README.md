# side-launcher

iPhone Duo 向けの自分用アプリの置き場です。

- `apps/SideLauncher` … サイドボタンから呼び出すランチャー（いまは通し確認用の最小アプリ）
- `apps/DuoCalendar` … カレンダーアプリ。画面も予定の読み書きも Swift で作ったネイティブアプリ（`Sources/`）。ボタン類は iOS 標準の Liquid Glass。以前の HTML 版の画面は、参考用に `Legacy/` に残してある（ビルドには含めない）。ホーム画面のウィジェット 10 種類（`Widgets/`）も同梱する。ウィジェットとアプリは、App Group `group.com.uki11.duocalendar` で設定を共有する

## ビルドのしくみ

- コードを更新すると、GitHub Actions がクラウド上の Mac で自動的にビルドします。
- アプリごとに ipa（署名なし）ができ、Actions の実行結果ページの「Artifacts」に並びます。
- 今後、署名して TestFlight に送る設定を足す予定です。

## 構成

- `apps/<アプリ名>/project.yml` … アプリの設定（XcodeGen 用）
- `apps/<アプリ名>/Sources/` … アプリのコード
- `.github/workflows/build.yml` … 自動ビルドの設定
