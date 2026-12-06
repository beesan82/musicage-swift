# MUSICAGE Swift 作業報告（2026-12-03）

3件とも実装は終えたが、**コミットはできていない**。このセッションでは `git add`／`git commit` が許可されず、変更は作業ツリーに置いたままになっている。項目ごとの3コミットにする手順はスクリプトにしてあり、リポジトリのルートで次を実行すればよい（index とコミットだけを書き、作業ファイルには触れない。push もしない）。

```
sh .work-notes/stages/commit-stages.sh
```

もう1つ、作業3は **Expo リポジトリを読めないまま**進めた。`~/workspace/projects/musicage` は作業ディレクトリの外で、Read・ls・git のどれも許可されなかった。棚卸しは `.work-notes/` にある 2026-12-01 付けの仕様メモ3本との突き合わせで、`feat/auto-follow-sync` ブランチは有無も中身も確認できていない。

コンパイルとテストはこの VM では実行できず、全変更が未検証。

## やったこと

### 前任の途中成果の扱い

BRIEF にあった未コミットの変更（MusicageEar の Package.swift と EarMatcher.swift）は、耳が Core の `MonotonicClock` を使うための依存追加とコメントの更新で、作業1の一部として妥当だったのでそのまま使った。作業ツリーには他にも前任の成果があり、作業1は実装が済んだ状態（`.work-notes/stages/01-clock.patch` として保存済み）、作業2は iPhone 側の途中までだった。どちらも読み直して引き継いだ。

### 作業1：Watch 単体の歌詞送りが止まる問題

- 時計を `MonotonicClock`（mach_continuous_time。スリープ中も進む）に統一した。アンカー、スケジューラの現在時刻、照合時刻、耳のフレーム時刻がすべて同じ基準になる。iPhone 側の StageModel と EarListener も同じ時計に揃えた。
- Watch は位置をタイマーで進めず、画面を描くたびにアンカーと時計から現在行を計算する（`LyricFollowSession`）。
- Watch の SHManagedSession を最初の照合で止めず、後続の結果を `LyricFollower` の規則に通す。同じ曲で差が 1,000ms 以上なら再アンカー、それ未満は無視、別の曲なら差し替え。
- テスト：`LyricFollowSessionTests`（12件）、`MonotonicClockRebaseTests`（5件）。

変更ファイル：`Sync/MonotonicClock.swift`、`Sync/LyricFollowSession.swift`（新規）、`MusicageEar` の `Package.swift`・`EarAnalyzer.swift`・`EarListener.swift`・`EarMatcher.swift`、`Watch/WatchStandaloneEar.swift`、`Watch/WatchContentView.swift`、`App/MusicageSpike/Stage/StageModel.swift`、テスト1ファイル。

### 作業2：読み取りボタンの廃止

- iPhone：「曲を読み取る」と「マイクを止める」を撤去。舞台を開いた時と、アプリが前面に戻った時にマイクを始める。未確定で音が鳴っている間は 5 秒おいて自動で読み直す。状態の行、失敗の文言、診断行は残した。マイクが拒否された／始められなかった時だけ「マイクをもう一度試す」が出る。
- 設定シートの「曲の自動読み取り」スイッチを外した（ボタンが無いと、切った時にアプリが何もしなくなるだけなので）。保存済みの値はファイルに残り、読まれない。**これは BRIEF に書かれていない判断なので、戻すなら言ってほしい。**
- Watch：「腕で読み取る」「止める」「閉じる」を撤去。前面にある間は自動で聞き取り、当たらずに 20 秒たつか失敗すると 5 秒おいて聞き直す。バックグラウンドではセッションを閉じ、持っている曲は時計で追い続ける。腕が曲を持っていない間は、iPhone から届いた曲名・歌詞行・メーターを状態表示の下に出す。
- テスト：`AutoRecognitionRetryTests`（10件）、`AutoListenWaitTests`（6件）。Expo の規則のテスト（`AutoRecognitionTests`）は既定動作のまま変えていない。

変更ファイル：`Recognition/AutoRecognition.swift`、`Chrome/StageChrome.swift`、`Stage/StageModel.swift`、`Stage/StageView.swift`、`Settings/SettingsView.swift`、`Watch/WatchStandaloneEar.swift`、`Watch/WatchContentView.swift`、テスト1ファイル（新規）。

### 作業3：棚卸しと輸入

棚卸しの表は SPIKE.md §8.10 に書いた。輸入したのは、仕様メモだけで値が決まるもの：

- reduced motion の残り（ランプを 0.3 に固定、フォロワ即時、ドロップ減光なし、グローなし、ドリフト停止）
- 質感の時刻を 1 時間で巻き戻す
- 現在行の接地シャドウ
- 前後の行：前行を右寄せ、どちらも印刷領域の中に収める
- 焼き付き回避ドリフトを、ワードマーク・操作群・名板・歌詞シートにも掛ける
- マイク失敗時に画面点灯維持を解除し、拍の状態を捨てる。開始失敗の文言を Expo に合わせる
- 試行が終わった直後にスケジューラを1回回す
- Watch 単体でも歌詞をキャッシュする
- `validateSongDirection` が行数 0 でクラッシュする誤りの修正
- テスト：`StageDisplayTests`（13件）、`ContextLineShiftTests`（6件）、`ValidateDirectionEmptyTests`（2件）

変更ファイル：`Stage/StageDisplay.swift`（新規）、`Direction/ValidateDirection.swift`、`Stage/StageRenderer.swift`、`Stage/StageView.swift`、`Stage/StageModel.swift`、`Glyph/TextureBackground.swift`、`Watch/WatchStandaloneEar.swift`、テスト1ファイル（新規）、`SPIKE.md`、`WATCH.md`。

### コミット一覧

まだ無い（HEAD は 5e5878c のまま）。スクリプトを実行すると次の3つができる。メッセージは `.work-notes/stages/msg-1.txt`〜`msg-3.txt`。

1. Follow lyrics on one sleep-counting clock, computed at display time
2. Remove the recognize buttons: an open app listens and reads on its own
3. Inventory against the Expo app (SPIKE.md 8.10) and port what the notes specify

スクリプトは実行して確かめられていない（`git apply` も許可されなかった）。1つ目に使う差分ファイルは、現在の作業ツリーの該当ファイルの `git diff` と一致することだけ確認した。

## 歌詞送りが止まる原因

特定できたこと（コード上）：

1. 位置計算の時計が `ProcessInfo.systemUptime` で、端末のスリープ中は進まない。Watch は手首を下ろすたびにスリープするので、位置が実際の曲から遅れ続ける。
2. 単体の耳は最初の照合でセッションを止めていたので、遅れを直す機会が無かった。

特定できなかったこと：

- 実機の症状がこの2つで説明し切れるか。再現確認をしていない。
- SHManagedSession が連続モードで、同じ曲の照合結果をどのくらいの間隔で返すか。返さなければ再アンカーは起きず、直るのは時計の分だけになる。
- 手首を下ろしている間の TimelineView の更新頻度。

## 棚卸しの結果と輸入の範囲

ロジック層（認識、同期、拍、演出、モーション、質感シェーダ）は移植済みで、差は舞台の見た目の細部に集まっていた。表は SPIKE.md §8.10。

残したものと理由：

- 待機時計の字の呼吸アニメーションと日付ベースラインのクランプ、plain 歌詞シートの組版、名板の組版、装飾の寸法、マイク状態 `requesting`、FixtureControl：仕様メモに式や寸法が無く、Expo のソースを読まないと書けない。
- コンテキスト行の accent の小ルールと、縦書き主行での左右配置：メモの記述だけでは位置が決まらない。
- `feat/auto-follow-sync`（自動追従、操作系の自動非表示、途中同期）：Expo 側を読めず、メモにも記述が無い。Swift の再アンカー規則は Swift 独自で、Expo のブランチとは照合していない。
- Expo の `__tests__` からの期待値の移植：読めなかったのでしていない。今回のテストの期待値は仕様メモの定数。
- メーターを reduced motion で止める処理：止めた時の見た目がメモから決まらない。

## テスト

実行したテストは無い。この VM に Swift が無く、追加・変更したテストはすべて未検証。期待値は手計算で確かめた。構文は、書いた箇所を目視で読み直した。

コンパイルが通るか不確かな箇所：

- `Watch/WatchStandaloneEar.swift` の SHManagedSession まわり（§8.9 から未ビルドの部分を引き継いでいる）
- `StageRenderer.swift` の `context.drawLayer` 内での影フィルタ（`.shadow(color:radius:x:y:)`）
- `StageView.swift` の TimelineView で包んだ操作群

## 実機で確かめること

Watch：

- アプリを開くだけで聞き取りが始まるか。マイク許可ダイアログの出方。
- 手首を下ろして 30 秒以上おいてから上げた時に、現在行が曲に合っているか。
- 1曲を最後まで流して、行送りが止まらないか。
- 曲が変わった時に、曲名と歌詞が切り替わるか。
- 聞き続けることによる電池の減り。

iPhone：

- 開くだけで読み取りが始まるか。失敗のあと自動で読み直すか。
- 音楽でない音（話し声など）が続く部屋で、25 秒ごとの読み直しが気にならないか。
- 現在行の影で描画が重くならないか。
- ワードマークと操作群がゆっくり動くのが気にならないか。

## 次の推奨作業

1. `sh .work-notes/stages/commit-stages.sh` でコミットし、Codemagic でビルドと `swift test` を回す。
2. Expo リポジトリを読める状態（作業ディレクトリを `~/workspace/projects` にする等）で、作業3の残りをやり直す。まず `feat/auto-follow-sync` の有無と中身、次に待機時計の呼吸と plain 歌詞シート。
3. 実機で Watch の行送りを確かめ、再アンカーのしきい値（1,000ms）と再試行の間隔（5 秒）を調整する。
