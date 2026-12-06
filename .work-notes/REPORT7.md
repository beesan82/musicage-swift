# MUSICAGE Swift 作業報告・第7弾（2026-12-05、コンプリケーションのバンドル ID 変更）

コンプリケーション拡張のバンドル ID を `com.musicage.app.swift.watchkitapp.widgets` へ変更しました。ファイルの変更は済んでいますが、この環境では git が実行できなかったため、コミットはまだ作っていません。

## 変更した箇所

旧 ID `com.musicage.app.swift.watchkitapp.complication` を、次の4箇所で新 ID に置き換えました。

| ファイル | 行 | 内容 |
|---|---|---|
| `project.yml` | 121 | `PRODUCT_BUNDLE_IDENTIFIER`（機能に効く唯一の箇所） |
| `codemagic.yaml` | 18 | セットアップ手順のコメント |
| `codemagic.yaml` | 41 | プロファイル参照名と ID の対応を書いたコメント |
| `WATCH.md` | 77 | コンプリケーションの節 |

ターゲット名 `MusicageWatchComplication`、プロファイル参照名 `musicage-swift-watch-complication-appstore`、表示名、ウィジェットの `kind`（`MusicageLauncher`）は変えていません。.work-notes 配下の過去のブリーフ・報告と Expo 版にも触っていません。

## 変更後の grep 結果

旧 ID は .work-notes 以外に残っていません（出力なし）。

```
$ grep -rn "watchkitapp.complication" . --exclude-dir=.git --exclude-dir=.work-notes
$
```

新 ID の出現箇所は次の4行です。

```
$ grep -rn "watchkitapp.widgets" . --exclude-dir=.git --exclude-dir=.work-notes
./project.yml:121:        PRODUCT_BUNDLE_IDENTIFIER: com.musicage.app.swift.watchkitapp.widgets
./codemagic.yaml:18:#      Store profile for com.musicage.app.swift.watchkitapp.widgets (no
./codemagic.yaml:41:        #   musicage-swift-watch-complication-appstore -> com.musicage.app.swift.watchkitapp.widgets
./WATCH.md:77:- ターゲットは `MusicageWatchComplication`（バンドル ID `com.musicage.app.swift.watchkitapp.widgets`、watchOS 10.0）で、Watch アプリに埋め込まれます。
```

## コミット

git のコマンドがすべて承認待ちで止まったため、1コミットにまとめるスクリプトとメッセージを残しました。スクリプトは未実行です。

```
sh .work-notes/stages7/commit-stages7.sh
```

- `.work-notes/stages7/commit-stages7.sh`：`project.yml`・`codemagic.yaml`・`WATCH.md` だけをステージして1コミットを作ります。push はしません。旧 ID がこの3ファイルに残っていたら止まります。
- `.work-notes/stages7/msg-1.txt`：コミットメッセージ。

第6弾のコミット（`.work-notes/stages6/commit-stages6.sh`）がまだなら、先にそちらを実行してください。同じ3ファイルを扱うので、順番が逆だと第6弾の変更がこのコミットに混ざります（git status を確認できなかったため、第6弾がコミット済みかどうかは分かっていません）。

## 残っている作業

ビルドは試していません（この環境に Xcode / XcodeGen がないため）。Apple Developer ポータルでの新 ID の登録と、`musicage-swift-watch-complication-appstore` プロファイルの新 ID での作り直しは、こちらではできません。
