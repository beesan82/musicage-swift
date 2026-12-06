# MUSICAGE Swift 作業指示・第6弾（2026-12-05、Watch コンプリケーション＝起動ランチャー）

あなたは実装担当です。対象リポジトリは ~/workspace/projects/musicage-swift（以下 Swift 版）。Expo 版 ~/workspace/projects/musicage は読み取りのみで、絶対に変更しないこと。

## 背景と目的

本人の実機報告：Apple Watch のモジュラー文字盤で MUSICAGE が選べない。原因は、Watch アプリにコンプリケーションの機能自体が無いこと。本人の選択は「まず起動だけの簡単なやつ」：文字盤に MUSICAGE が出て、タップで Watch アプリが開くランチャー。曲名や歌詞の表示は今回やらない（データ共有＝App Group は入れない）。

## やること

1. **WidgetKit の拡張ターゲットを Watch アプリに追加する。**
   - バンドル ID：`com.musicage.app.swift.watchkitapp.complication`
   - 対応ファミリ：`accessoryCircular`、`accessoryRectangular`、`accessoryInline` の3つ（モジュラーの小さい枠と大きい枠の両方に出るように）。
   - 中身は静的な1エントリ（タイムラインは `.never` でよい）。表示は「MUSICAGE」の文字を基本とし、円形では収まる形（短い文字か音楽記号のシンボル）にする。タップで Watch アプリが開くのは WidgetKit の既定動作でよい（特別なリンクは付けない）。
   - 曲の状態・歌詞などの動的データは読まない。App Group は追加しない。
2. **project.yml（XcodeGen）を更新する。** 拡張ターゲットを定義し、Watch アプリに埋め込まれるようにする。既存の iPhone アプリ／Watch アプリの構成は壊さない。署名まわりの設定は既存ターゲットの書き方に揃える。
3. **codemagic.yaml を更新する。** 拡張のバンドル ID に対するプロファイル参照を追加する。参照名は `musicage-swift-watch-complication-appstore` とする（実プロファイルの登録は相棒がポータル側で行うので、yaml 側はその名前で参照する形にする）。既存の2つの参照と証明書の扱いは変えない。
4. 拡張の表示が MUSICAGE の見た目の格（セリフ系の字・余白）に沿うようにする。色は文字盤側の tint に任せる前提で、単色で成立する形にする。

## 制約

- 変更は項目ごとにローカルコミットする（user.name "Muse (aibou)"、user.email "hachibader@gmail.com"）。git add/commit が許可されない環境なら .work-notes/stages6/ へコミット用スクリプトと項目別メッセージを残すこと。push はしない。
- 実在曲の歌詞・曲名をコードやフィクスチャに書かない。
- この VM には Swift/Xcode が無い。書き終えたファイル（特に project.yml と拡張のコード）は目視で再点検すること。XcodeGen の文法ミスはビルド全体を落とすので、既存ターゲットの書き方と厳密に揃える。

## 報告

最終報告を ~/workspace/projects/musicage-swift/.work-notes/REPORT6.md に日本語で書くこと：
- やったこと（追加したターゲットとファイル、project.yml と codemagic.yaml の変更点）
- 署名・登録まわりで相棒（ポータル側）がやる必要のある作業のリスト（App ID 登録、プロファイル作成、Codemagic への登録など、漏れなく）
- 実行したテストと結果（実行できないものは「未検証」と明記）
- 実機で確かめる必要があること（モジュラーの大きい枠・小さい枠の両方に出るか、タップで開くか）
- 次の推奨作業
