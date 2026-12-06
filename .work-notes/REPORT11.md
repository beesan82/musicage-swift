# REPORT11 — entitlements から shazamkit キーを外した（ビルド11のアーカイブ失敗の修正）

iPhone と Watch の .entitlements と project.yml の `properties` から `com.apple.developer.shazamkit` を外した。App Group はそのまま。コードとテストは触っていない。この VM には Xcode が無いのでビルドは未確認で、Python の検証スクリプトも実行が承認待ちで通らなかった（下の「確認」を参照）。

## 変更したファイル

| ファイル | 変更 |
| --- | --- |
| `App/MusicageSpike/MusicageSpike.entitlements` | shazamkit キーを削除。空の dict（`<dict/>`）の plist にした |
| `Watch/MusicageWatch.entitlements` | shazamkit キーを削除。App Group は残した |
| `project.yml` | MusicageWatch の `entitlements.properties` から shazamkit を削除。iPhone ターゲットの ShazamKit コメントと、Watch ターゲット冒頭のコメントを書き直した |
| `codemagic.yaml` | 手順1のコメントを修正（後述） |
| `WATCH.md` | Watch 単体スパイクの節に「2026-12-06 の変更」を追記 |
| `SPIKE.md` | §8.8 の末尾に1段落の追記 |

## entitlements の中身（全ターゲット）

MusicageSpike（iPhone）

- 前：`com.apple.developer.shazamkit = true`
- 後：空（キーなし）

MusicageWatch

- 前：`com.apple.developer.shazamkit = true`、`com.apple.security.application-groups = [group.com.musicage.app.swift]`
- 後：`com.apple.security.application-groups = [group.com.musicage.app.swift]`

MusicageWatchComplication（変更なし）

- 前後とも：`com.apple.security.application-groups = [group.com.musicage.app.swift]`

## project.yml との同期

生成元はターゲットごとに違う。

- MusicageWatch と MusicageWatchComplication は `properties` を持つ。XcodeGen は `properties` からファイルを書き直すので、こちらが生成元になる。BRIEF10 の形（ファイルと `properties` に同じ内容を書く）を保ち、Watch はファイルと `properties` の両方から shazamkit を外した。再生成しても、しなくても、中身は App Group だけになる。
- MusicageSpike は `path` だけで `properties` が無い。XcodeGen はファイルを書き換えないので、チェックインしたファイルがそのまま使われる。ファイル側を空の dict にすればよく、project.yml に `properties` は足していない。`CODE_SIGN_ENTITLEMENTS` に空の entitlements が指定されるだけで、署名には影響しないはず。

同期の確認用に `.work-notes/stages11/check_config.py` を置いた。全ターゲットのファイルと `properties` に shazamkit が無いこと、`properties` を持つターゲットはファイルと一致すること、iPhone は空・Watch と拡張は App Group だけであること、リポジトリ内のどの .entitlements にも shazamkit が無いことを確かめる。

なお、`.work-notes/stages10/check_config.py` には「MusicageWatch: keeps the ShazamKit entitlement」という確認があり、今は FAIL になる。BRIEF10 の記録なので書き換えていない。今後は stages11 の方を使ってほしい。

## grep の洗い出し

`com.apple.developer.shazamkit`（と ShazamKit の entitlement への言及）を `.git` を除いて洗った結果。

消した・直したもの：

- 2つの .entitlements と project.yml の `properties`：キーを削除。
- project.yml の iPhone ターゲットのコメント：「App Service とエンタイトルメントの両方が要る、無いと error 102」と書いていた。許可は App Service だけでキーは無い、宣言するとアーカイブが止まる（ビルド11）、という内容に書き直した。
- project.yml の Watch ターゲット冒頭のコメント：「iPhone と同じ ShazamKit entitlement を持つ」を「Watch の App ID でも App Service の有効化が要る（キーは無い）」に直した。
- codemagic.yaml 手順1のコメント：「ShazamKit is not used by this spike」と古いままだったので、「この App ID と Watch の App ID で App Service を有効化する。それが許可のすべてで、.entitlements にキーを足さない」に直した。

残したもの：

- WATCH.md 46行目（Watch 単体スパイクの表の entitlements の行）：WATCH.md は古い表を残して下に変更を足す書き方なので、表は残し、同じ節に「2026-12-06 の変更」を追記した。App Service を両 App ID で有効化しておく必要がある旨もそこに書いた。
- WATCH.md 116行目、codemagic.yaml 手順5〜7など、App Service・App Group の有効化の記述：正しいのでそのまま。
- SPIKE.md §8.8（260行目）と §8.9（295行目）：その時点の作業記録なので本文は変えず、§8.8 の末尾に「BRIEF11 で外した、§8.9 の Watch 側も同じ」という追記を1段落だけ足した。
- SPIKE.md §6（143行目）と §7.2（166行目）：「entitlement キーは無く、有効化はポータル側だけ」と書いてあり、今回の結論と合っているのでそのまま。
- `Packages/MusicageEar/Sources/MusicageEar/EarListener.swift` 149行目のコメント「(the App Service / entitlement is missing)」：エラー 202 の説明。キーの宣言を指しているとも読めるが、ShazamKit の利用コードは触らない範囲なので残した。直すなら「the App Service is not enabled」にする程度。
- `.work-notes/` 内の BRIEF11 と stages5・stages10 の記録：過去の記録なので触っていない。

## 気になる点

SPIKE.md §8.8 では、shazamkit キーを足した理由を「無いとセッションが拒否される（102）」としていたが、同じ節で「これが原因だったとは断定しない」とも書いている。実機で 102 が出た記録は無く、BRIEF11 の根拠（Expo 版はキー無しで照合できている）と矛盾はしない。ただ、ビルド4〜10 はキーを宣言したままアーカイブが通っていたので、App Group 用にプロファイルを再発行する前の古いプロファイルには、たぶんキーが載っていた。キーを外したビルドで実機の照合が通るかは、まだ確かめていない。次の実機では、iPhone と Watch 単体の両方で照合が通るかを見て、失敗したら診断行のコードを控えてほしい（102 か 202 ならキーの問題を疑う）。

## 確認

- `grep` で、`.work-notes/` 以外に shazamkit キーが残っているのは project.yml・WATCH.md・SPIKE.md の説明文だけで、.entitlements と `properties` には無いことを確かめた。
- `python3 .work-notes/stages11/check_config.py` はこのセッションでは実行できなかった（実行に承認が要り、通らなかった）。コミット前に一度流してほしい。全部 `ok` なら同期は取れている。
- テストは変更していない。entitlements とコメントだけの変更なので、539件はそのまま通るはず（未実行）。

## コミット

`.work-notes/stages11/commit-stages11.sh` に1コミット分のスクリプトを置いた（メッセージは `msg-1.txt`）。対象は変更した6ファイル（2つの .entitlements、project.yml、codemagic.yaml、WATCH.md、SPIKE.md）で、push はしない。stages10 以前のスクリプトをまだ流していなければ、先にそちらを流すこと。

```
python3 .work-notes/stages11/check_config.py
sh .work-notes/stages11/commit-stages11.sh
```
