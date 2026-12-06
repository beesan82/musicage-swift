# MUSICAGE Swift 作業報告・第6弾（2026-12-05、Watch コンプリケーション＝起動ランチャー）

起動だけのコンプリケーションを WidgetKit の拡張として足し、project.yml と codemagic.yaml を合わせました。ビルドは一度も通していません（この VM に Swift/Xcode/XcodeGen が無い）。コミットもまだ作っていません（この環境では git の実行が許可されませんでした）。項目別にコミットするスクリプトを `.work-notes/stages6/commit-stages6.sh` に置いてあります。

ブリーフと違う点が1つあります。codemagic.yaml には、プロファイルを名前で参照する行がもともとありませんでした。そのため、参照名 `musicage-swift-watch-complication-appstore` は yaml のコメントに書いただけで、設定の値としては入っていません（下の「codemagic.yaml」）。

## やったこと

### 追加したターゲットとファイル

- ターゲット：`MusicageWatchComplication`（app-extension、watchOS 10.0、バンドル ID `com.musicage.app.swift.watchkitapp.complication`）
- `WatchComplication/MusicageComplication.swift`（新規）：ウィジェット本体。
  - 対応ファミリは `accessoryCircular`、`accessoryRectangular`、`accessoryInline` の3つ。
  - エントリは1つで、タイムラインは `.never`。曲の状態も歌詞も読みません。
  - リンクは付けていません。タップで Watch アプリが開くのは WidgetKit の既定動作に任せています。
  - 文字盤を編集する画面に出る名前は「MUSICAGE」、説明は「MUSICAGE を開きます。」です。
- `WatchComplication/Info.plist`（新規）：`NSExtension`（`com.apple.widgetkit-extension`）だけを書いたもの。
- App Group と entitlements は追加していません。

フォルダを `Watch/` の中ではなく隣に置いたのは、Watch ターゲットが `Watch/` を丸ごとコンパイルするためです。中に置くと `@main` が2つになってビルドが落ちます。

### 見た目（項目4）

- 円形（モジュラーの小さい枠）：セリフ体の「M」1字。下に watchOS 標準の丸い下地（`AccessoryWidgetBackground`）。「MUSICAGE」は円に収まらないので頭文字にしました。
- 長方形（モジュラーの大きい枠）：字間を空けたセリフ体の「MUSICAGE」を左寄せで1行、その下に短い罫を1本。残りは余白です。
- インライン：「MUSICAGE」の文字だけ。この枠の書体は文字盤側が決めるので、セリフにはなりません。
- 書体は Watch アプリの名板と同じシステムのセリフ（`design: .serif`）です。同梱フォントは拡張に入れていません。
- 色は指定していません。文字に `widgetAccentable()` を付けてあるので、文字盤の色が付く設定ではその色に、そうでなければ単色になります。

### project.yml

- `MusicageWatchComplication` ターゲットを追加。
- `MusicageWatch` の `dependencies` に `- target: MusicageWatchComplication` を追加。これで XcodeGen が拡張を Watch アプリに埋め込みます。
- スキームの `build.targets` に `MusicageWatchComplication: all` を追加。
- iPhone アプリと Watch アプリの既存の設定は、上の依存1行のほかは変えていません。
- 署名は既存の2ターゲットと同じで、project.yml には何も書かず `xcode-project use-profiles` に任せます。

既存ターゲットに無い書き方を3つ使っています。どれも拡張に要るものです。

- `INFOPLIST_FILE: WatchComplication/Info.plist`：`NSExtension` の辞書は `INFOPLIST_KEY_` の設定では書けないため。`GENERATE_INFOPLIST_FILE: YES` と併用し、名前とバージョンはビルド設定から足されます。
- `sources` の `excludes: [Info.plist]`：Info.plist がリソースとしてコピーされないようにするため。
- `SKIP_INSTALL: YES`：埋め込まれる側のターゲットが単独でアーカイブに入らないようにするため。

### codemagic.yaml

- `ios_signing` は変えていません（`distribution_type: app_store` と `bundle_identifier: com.musicage.app.swift` のまま）。証明書の扱いも同じです。
- 今の形は、Codemagic に取り込んであるプロファイルのうち、バンドル ID がこの値か、この値で始まるものを Codemagic が選ぶ形です。Watch 側のプロファイルはビルド1からこの形で当たっているので、拡張のプロファイルも取り込めば同じように選ばれるはずです（Codemagic の資料では確かめられていません。この環境から資料のページを開けませんでした）。
- 追加したのはコメントだけです。`bundle_identifier` の上に3つの参照名とバンドル ID の対応を書き、冒頭の手順に「6. コンプリケーションの App ID とプロファイルを作り、`musicage-swift-watch-complication-appstore` の名前で Fetch する」を足しました。
- 名前で参照する形（`provisioning_profiles:` と `certificates:` を並べる形）に書き換えることもできますが、証明書の参照名も yaml に書く必要があり、「証明書の扱いは変えない」に反するので見送りました。

### WATCH.md

「文字盤のコンプリケーション（2026-12-05）」の節を足しました。

### コミットのやり方

`sh .work-notes/stages6/commit-stages6.sh` で4つのコミットができます（user.name "Muse (aibou)"、push はしません）。

1. `WatchComplication/`（コードと Info.plist。項目1と4）
2. `project.yml`（項目2）
3. `codemagic.yaml`（項目3）
4. `WATCH.md`

メッセージは `msg-1.txt`〜`msg-4.txt` です。スクリプトは実行していません。`project.yml`・`codemagic.yaml`・`WATCH.md` に前の弾の未コミットの変更が残っていた場合は、それも一緒に入ります（各コミットの前に `git diff --stat` を出します）。

## 相棒（ポータル側）がやる作業

次のビルドの前に全部要ります。3 までが済んでいないと、アーカイブが署名で落ちます。

1. **Apple Developer：App ID の登録。** バンドル ID `com.musicage.app.swift.watchkitapp.complication`（Explicit）。Capabilities は無し（ShazamKit も App Groups も付けない）。
2. **Apple Developer：App Store 用プロファイルの作成。** 上の App ID に対して、既存の2つと同じ配布証明書（WATCH.md の記録では pocketagent-dist）で作る。
3. **Codemagic：プロファイルの取り込み。** codemagic.yaml settings → Code signing identities → Fetch profiles で取り込み、参照名を `musicage-swift-watch-complication-appstore` にする。
4. **コミットと push。** `commit-stages6.sh` を実行し、中身を確かめてから push する（push はこちらではしていません）。
5. **Codemagic でビルドを開始する。** 手動開始のワークフロー `ios-testflight`。

やらなくてよいこと：

- App Store Connect のレコードの追加（拡張は同じアプリの一部）。
- 既存の2つの App ID とプロファイルの作り直し（Capabilities を足していないので、そのまま使えます）。
- 証明書の追加（既存の配布証明書を使います）。

## 実行したテストと結果

- Swift のビルド、XcodeGen の生成、署名、実機：すべて未検証です。
- yaml と plist の構文チェック：未検証（この環境では python の実行も許可されませんでした）。
- 目視での再点検：実施。`MusicageComplication.swift`、`Info.plist`、project.yml の追加部分（字下げ、キー名、既存ターゲットとの並び）、codemagic.yaml（変更はコメント行だけ）を読み直しました。
- 単体テストは足していません（拡張にロジックが無いため）。

ビルドで落ちるとしたら、の候補を、確かでない順に挙げます。

1. プロファイルの選ばれ方。拡張のプロファイルが「バンドル ID が前方一致」で選ばれるというのは、Watch 側の実績からの推測です。選ばれなければ `use-profiles` の後のアーカイブで「プロファイルが無い」と落ちます。その時は `ios_signing` を名前で並べる形に替えます。
2. `agvtool new-version -all`。拡張の Info.plist に `CFBundleVersion` が無いので、警告が出るかもしれません。ビルド番号そのものはビルド設定（`CURRENT_PROJECT_VERSION`）から入るので、通るはずです。
3. `sources` の `excludes` の書き方。XcodeGen の文法としては正しいはずですが、このリポジトリでは初めて使います。
4. Swift のコード。watchOS 10 の API だけを使っています（`containerBackground(for: .widget)`、`AccessoryWidgetBackground`、`widgetAccentable`）。

## 実機で確かめる必要があること

1. モジュラーの文字盤の編集画面で、MUSICAGE が選べるか。
2. 小さい枠（円形）に「M」が出るか。字が欠けていないか、小さすぎないか。
3. 大きい枠（長方形）に「MUSICAGE」が1行で出るか。40mm と 44mm のどちらでも、字が縮みすぎたり切れたりしていないか。
4. タップで Watch アプリが開くか（小さい枠、大きい枠の両方）。
5. 文字盤の色を変えた時に、字がその色になるか。単色の文字盤でも読めるか。
6. インラインの枠がある文字盤で「MUSICAGE」が出るか。
7. 見た目の格：セリフの字と余白が、Watch アプリの名板と同じ物に見えるか。円形の「M」が MUSICAGE だと分かるか（分かりにくければ音符のシンボルに替えられます）。
8. TestFlight で更新した後、文字盤の候補に出るまでに Watch の再起動が要るかどうか。

## 次の推奨作業

1. 上の「相棒がやる作業」の 1〜5 を済ませて、ビルドを1回通す。
2. 実機で 1〜8 を見る。
3. 見た目の直し（円形の字、長方形の字の大きさと罫）は、実機の写真を見てから決める。
4. 曲名や歌詞を文字盤に出す段階へ進むなら、App Group の追加（3つの App ID とプロファイルの作り直しを伴う）と、アプリからの `WidgetCenter` での更新が要ります。今回は入れていません。
