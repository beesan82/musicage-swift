# MUSICAGE Swift 作業指示・第9弾（2026-12-05、LrclibClient.swift の整形）

対象リポジトリは ~/workspace/projects/musicage-swift。Expo 版には触らないこと。

## やること

`Packages/MusicageCore/Sources/MusicageCore/Recognition/LrclibClient.swift` は、以前の作業でファイル全体のインデントが落ちた状態になっている（第8弾の報告書でも言及あり）。ビルド10がこの状態で全テスト合格したことを確認済みなので、整形だけを行う。

- インデントと空白を Swift の標準的な形に戻す。**動作は一切変えない**：文の順序、識別子、文字列、数値、コメントの文面はそのまま。空白と改行位置だけを直す。
- 他のファイルには触らない。
- 整形前後で「空白を除いた内容が同一であること」を確認する方法（例：`git diff -w` で差分が空になること）を報告書に書く。こちらで git が実行できない場合は、確認手順を相棒が実行できる形で残すこと。

## 制約と報告

- 変更は1コミットにまとめる。git が実行できない環境なら .work-notes/stages9/ にコミット用スクリプトとメッセージを残すこと。push はしない。
- 報告は ~/workspace/projects/musicage-swift/.work-notes/REPORT9.md に日本語で簡潔に：整形した範囲と、動作不変の確認方法。
