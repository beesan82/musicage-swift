# BRIEF11 — entitlements から shazamkit キーを外す（ビルド11のアーカイブ失敗の修正）

## 背景（確定した事実）

- Codemagic ビルド #17（アプリのビルド11相当）がアーカイブで失敗した。テストは全539件合格。
- xcodebuild ログのエラーは1件だけ：
  `error: Entitlement com.apple.developer.shazamkit not found and could not be included in profile. (in target 'MusicageWatch')`
- ポータル側を実物で検証した結果：App Group 用に再発行した Watch / iPhone 両プロファイルの Entitlements には `com.apple.security.application-groups` はあるが `com.apple.developer.shazamkit` は**無い**。App ID の App Services で ShazamKit を付け直して保存しても、プロファイルを新規作成しても、キーは載らなかった（UUID を変えて3回確認済み）。
- 理由：ShazamKit は現在「App Services」型で、許可は App ID 側のサービス有効化＋埋め込みプロファイルで証明される。プロファイルの Entitlements に shazamkit キーは載らないのが現仕様。裏付け：Expo 版 MUSICAGE は entitlements に shazamkit キーを持たないのに、実機で ShazamKit カタログ照合が動いている。
- したがって、アプリ側の .entitlements ファイルに残っている `com.apple.developer.shazamkit` キーが、手動署名のアーカイブ検証と衝突している。これを外すのが修正。

## やること

1. 次の2ファイルから `com.apple.developer.shazamkit` キー（`<key>com.apple.developer.shazamkit</key><true/>`）を取り除く：
   - `App/MusicageSpike/MusicageSpike.entitlements`（キーだけになるので、空の dict の plist として正しい形に保つ）
   - `Watch/MusicageWatch.entitlements`（`com.apple.security.application-groups` は残す）
2. `project.yml` 側の entitlements 定義（各ターゲットの `entitlements.properties` 等、XcodeGen が .entitlements を生成する元）も同じ内容にそろえる。BRIEF10 で「ファイルと properties の両方に同じ内容を書く」形になっているはずなので、片方だけ変えて食い違いを作らないこと。生成元がどちらかを確認し、再生成しても同じ結果になる状態にする。
3. リポジトリ内で `com.apple.developer.shazamkit` を参照している他の箇所（コメント・ドキュメント含む）を grep で洗い、残すべきもの（App Services を有効化しておく必要がある旨の記述など）と消すべきものを区別して報告する。WATCH.md 等の「ShazamKit App Service を両 App ID で有効化」という記述は**正しいので残す**（許可の本体はそちら）。
4. テストは変更なしで全件通るはず（entitlements のみの変更）。テストコードは変更しない。

## やらないこと

- App ID / ポータル側の変更（こちらで対応済み）。
- ShazamKit の利用コード（SHManagedSession 等）の変更。
- application-groups の変更。

## 報告（REPORT11.md、日本語）

- 変更したファイルと、変更前後の entitlements の中身（全ターゲット分）。
- project.yml との同期をどう担保したか。
- grep の洗い出し結果（残した参照とその理由）。
- コミットはステージ用スクリプトを `.work-notes/stages11/` に残す形で（従来どおり、git 実行は相棒側）。
