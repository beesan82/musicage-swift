# MUSICAGE Swift 作業指示・第7弾（2026-12-05、コンプリケーションのバンドル ID 変更）

対象リポジトリは ~/workspace/projects/musicage-swift。Expo 版には触らないこと。

## 背景

第6弾で追加した Watch コンプリケーション拡張のバンドル ID `com.musicage.app.swift.watchkitapp.complication` が、Apple Developer ポータルで「not available」のエラーになり登録できない（他で使用済み等の理由は Apple 側が明かさない）。そのため末尾を変える。

## やること

バンドル ID を `com.musicage.app.swift.watchkitapp.widgets` へ変更する。出現箇所は次の3ファイル：

1. `project.yml`：`PRODUCT_BUNDLE_IDENTIFIER`（機能に効く唯一の箇所）
2. `codemagic.yaml`：コメント内の2箇所
3. `WATCH.md`：コンプリケーションの節の1箇所

それ以外（ターゲット名 `MusicageWatchComplication`、プロファイル参照名 `musicage-swift-watch-complication-appstore`、表示名など）は変更しない。.work-notes 配下の過去のブリーフ・報告は履歴なので書き換えない。

## 制約と報告

- 変更は1コミットにまとめる。git が実行できない環境なら .work-notes/stages7/ にコミット用スクリプトとメッセージを残すこと。push はしない。
- 報告は ~/workspace/projects/musicage-swift/.work-notes/REPORT7.md に日本語で簡潔に：変更した箇所の一覧と、変更後の grep 結果（旧 ID が .work-notes 以外に残っていないことの確認）。
