# MUSICAGE Swift 作業報告・第2弾（2026-12-03）

BRIEF2 の4項目は実装まで終えたが、**コミットはできていない**。この環境では git のコマンドがすべて拒否されたので、前回と同じく、コミット用のスクリプトと項目別のメッセージを残した。リポジトリのルートで次を実行すると4コミットになる（index とコミットだけを書き、作業ファイルには触れない。push もしない）。

```
sh .work-notes/stages2/commit-stages2.sh
```

コンパイルとテストはこの VM では実行できず、全変更が未検証。スクリプトも実行して確かめられていない。

Expo 版（`~/workspace/projects/musicage`）は読んだだけで、何も変えていない。

## やったこと

### 前回セッションの途中成果の扱い

作業ツリーに残っていた未コミットの成果は、Expo の実ソースと1行ずつ突き合わせてから引き継いだ。

- 自動追従まわり（`SongFollow`・`SongShift`・`TransientControls`・`LineScheduler`・`AutoRecognition` と、それを使う `StageModel`・`StageView`・`StageChrome`・`SettingsView`）：Expo と一致していて、アプリへの配線も済んでいた。直した所は無い。
- `IdleComposition`・`Nameplate`・`PlainSheet`：3つとも Expo と一致していた。`PlainSheet.swift` は上限で途切れた時に書いていたファイルだが、欠けてはいなかった。直したのは細部だけ（空白の判定を JavaScript と同じ集合にする、曲名の型を名板とそろえる、幅 0 の時に落ちないようにする、日付から時計の値を作る初期化子を足す）。
- この3つは Core に置かれただけで、アプリからは使われていなかった。今回つないだ。

### 1. 棚卸しのやり直し

SPIKE.md §8.10 の表を、Expo の `src/` 全体と `modules/expo-musicage-ear` を Swift の実コードと突き合わせた内容に書き換えた。訂正点は下の「棚卸しの訂正点」。

### 2. feat/auto-follow-sync の確認と輸入

状態と輸入の中身は下の「feat/auto-follow-sync」。

### 3. 残りの輸入

- 待機時計：組みを Core の `composeClock` に替えた（日付ベースラインのクランプ、時刻の上端のクランプを含む）。入りは rise、影は時計全体に1つ、キャプションは濃さ 0.6 とアクセント罫。
- 名板と plain 歌詞シート：SwiftUI の Text による簡易版をやめ、Core の `composeNameplate`・`composePlainSheet` の組みを Canvas に描く。曲名は舞台の行として入り、歌詞シートの本文は 1.5 秒待って 1.2 秒で現れる。ランプは歌詞シートの本文に当たる。
- 装飾：rule・二重の frame・circle・grid・numeral を Expo の寸法と色で描く。行とコンテキスト行は、装飾が使う分だけ内側に組む（`lineArea`）。
- コンテキスト行：Expo の `contextLine` を移した。縦書きの主行では左右に置き、10×2 のアクセント罫が付き、fade で入る。前回入れた代用（`contextLineShift`）は消した。
- マイク状態 `requesting`：耳を始めてから最初のフレームが届くまでは、状態表示が `IDLE` のままで、画面点灯維持もせず、ShazamKit にも聞かない。
- バックグラウンドでの停止：バックグラウンドへ行くと耳を止め、前面に戻ると始め直す（Expo の §10.2）。
- reduced motion のメーター：フォロワを 0 に固定し、ピークとフラッシュを出さず、パターンの切り替えは即時。
- 棚卸しで見つけて Expo に合わせた細部：字の動きの順番は空白を数えない、先行時間は 0 で止める、メーターの色はサージ込みのインク、耳が失敗したらネイティブ側も止める、停止時に帯域の値を捨てる、停止してもパターンの観測を続ける。

輸入しなかったものと理由：

- 待機時計の字の呼吸アニメーション：Expo にも無かった。時計は rise で入って止まる。`breathe` は昔の待機ポスター用で、今は何も使っていない。
- FixtureControl：開発ビルド（`__DEV__`）でだけ出る、架空の曲を流す仕掛け。ShazamKit の無い Expo Go で舞台を動かすための物で、Swift は実機で耳が動くので対象外にした。
- 「再同期」ボタン：Swift は読み取りボタンを持たない設計なので入れていない。
- 設定シートの「曲の自動読み取り」：指示どおり触っていない。
- 字の濃淡グラデーション、アクセント行の強調字の色とその移り、太い書体の縁取り、グローが字の動きに付いていく処理、サージの色の混ぜ方（ガンマ 2.2）：今回の棚卸しで初めて分かった未移植。どれも描画の作り込みで、実機で見ないと合否を決められないので、表に書いて残した。
- ドロップ後に待機キャプションが1字ずつ出る動き、曲が替わる時に歌詞シートの本文が 0.4 秒で消える動き、名板の曲名のグロー：同じ理由で残した。
- 割り込み（通話など）の扱い：Expo は文言を出して止まり、Swift は文言を出さず自動復帰に任せる。どちらが良いかは実機で見てから決める方がよいので変えていない。

### 4. テスト

Expo の `__tests__` の入力と期待値をそのまま移した。テスト内の文字列は Expo のテストにある架空の物だけを使っている。

| Swift のテスト | 件数 | 元の Expo のテスト |
| --- | --- | --- |
| `SongFollowTests.swift`（SongShift 10、SongFollow 22、AutoRecognitionExpo 6、TransientControls 12） | 50 | `songShift`・`songFollow`・`autoRecognition`・`useTransientControls` |
| `LineSchedulerTailTests.swift` | 26 | `lineScheduler`・`lyricClock` |
| `IdleCompositionTests.swift` | 26 | `idleComposition` |
| `NameplateTests.swift` | 22 | `nameplate` |
| `PlainSheetTests.swift` | 38 | `plainSheet` |
| `OrnamentContextTests.swift` | 16 | `LyricStage.test.tsx` の装飾とコンテキスト行の節 |
| `StageDisplayTests.swift` | 16 | 代用のテスト6件を消し、キャプションの定数1件を足した |

移せなかったのは、React のフックの描画に依存する部分（タイマーは時刻を渡す形に直した）と、Swift の型に無い項目の検査。`SongShiftTests` の期待値は、数千フレームの追従を手で追えないので、Expo のテストと入力・期待値が同じであることだけ確かめた。

### 変更ファイル

- Core（新規）：`Recognition/SongFollow.swift`・`SongShift.swift`、`Stage/TransientControls.swift`・`IdleComposition.swift`・`Nameplate.swift`・`PlainSheet.swift`・`Ornaments.swift`・`ContextLine.swift`
- Core（変更）：`Recognition/AutoRecognition.swift`、`Sync/LineScheduler.swift`、`Stage/StageDisplay.swift`
- アプリ：`Stage/StageRenderer.swift`・`StageModel.swift`・`StageView.swift`・`StageSceneBuilder.swift`、`Chrome/StageChrome.swift`、`Settings/SettingsView.swift`
- テスト：上の表の7ファイル
- 文書：`SPIKE.md` §8.10

### コミット（スクリプトが作る物）

メッセージは `.work-notes/stages2/msg-1.txt`〜`msg-4.txt`。スクリプトは HEAD が f2a7859 でなければ止まる。

1. Import the Expo branch feat/auto-follow-sync: follow song changes, transient controls
2. Port the Expo typesetting: idle clock, nameplate, plain lyric sheet, ornaments, context lines
3. Draw the stage from the ported typesetting; ear requesting state and background stop
4. SPIKE.md 8.10: redo the inventory against the Expo sources

1つ目は `.work-notes/stages2/01-files/` に置いたファイル（前回セッションが自動追従を入れ終えた時点の写しと、見直したテスト）を使う。アプリ側の3ファイルはそのあと項目3で変わったためで、Core 側は今の作業ツリーと同じ。

## 棚卸しの訂正点

前回の表（仕様メモ由来）と実ソースで違っていた所。

- 待機時計の「呼吸アニメーション」は残り物ではなかった。Expo に無い。
- 「タップで操作群を隠す：手動のみ」は誤り。Expo は自動で消える。
- 装飾は寸法だけでなく形も違っていた。frame は角丸の1本線ではなく二重の角罫で、色はアクセントではなくインク。rule は行の上ではなく下（縦書きは右）。grid と numeral も Expo は描ける。
- コンテキスト行の「右寄せとクランプ」は Swift の代用で、Expo の配置（主行の右端・左端に揃える、縦書きは左右）とは違っていた。
- 「拍エンジン、サージ色、モーション：移植済み」のうち、サージ色は混ぜ方が違う。字の描画（グラデーション、アクセントの色、縁取り）は表に項目が無かった。
- 帯域メーターは reduced motion で止まらなかった（表には書いてあり、今回直した）。色もサージを反映していなかった。
- ランプの焦点は歌詞シートで待機位置のままだった（表には書いてあり、今回直した）。
- 表に無かった差：割り込み時の挙動、バックグラウンドでの停止、焼き付き回避ドリフトの動き方、LRCLIB への問い合わせの細部（曲名に `+` がある時の符号化は推定で、実行して確かめてはいない）、設定の開発用欄が製品ビルドにも出ること。
- ロジック層（拍、エネルギー、演出ルール、パレット、モーション、質感シェーダ、ビジュアライザの選択、耳の解析）は、実ソースと照らしても同一だった。

## feat/auto-follow-sync

状態：ブランチはあるが、**コミットが1つも無い**。2026-12-02 に `feat/stage-patterns` の先頭（63e4e68）から切っただけで、中身は Expo の作業ツリーに未コミットで置かれている（設計書 §10 と 25 ファイル、同日 22:41〜22:50 の更新）。`master`（c2e33bb）にはマージされていない。git を実行できなかったので、ブランチの位置は `.git` の参照と reflog を読んで確かめた。`git status` による差分の確認はしていない。

輸入した内容：

- 自動追従（§10.1）：いつ ShazamKit に聞き直すかを決める `SongFollower` と、音の変化を見る `SongShiftWatch`。確かな合図は従来どおりで、推測の合図（短い切れ目、歌詞の後の切れ目、音の変化、歌詞の後も続く音）が加わる。推測は曲ごとに間隔を空ける（確定から 20 秒は聞かない、30 秒から倍々で 8 分まで）。
- 操作層（§10.2）：普段は描かず、舞台をタップすると出て、最後に触ってから 5 秒で消える。設定シートが開いている間は消えない。
- 途中からの同期（§10.3）：足す物が無かった。Swift の耳はすでに `predictedCurrentMatchOffset` を読み、位置を「照合位置＋経過時間」で出している。期待値のテストだけ移した。

Swift 独自に残した点：

- 未確定の部屋を 5 秒おいて読み直す規則（前回入れた、読み取りボタンの代わり）。追従の「確かな合図」の1つとして組み込んである。この規則を切れば、追従は Expo と同じ動きになる。
- 推測で始めた照合が外れても、舞台の曲は確定のまま扱う（Expo の「外れても照合1回で済む」に合わせるため。上の規則が失敗を未確定と読まないようにしている）。

再アンカー規則との関係：Swift の `LyricFollower`（差が 1,000ms 以上なら取り直す）は Watch 単体の連続セッション専用。iPhone は Expo と同じく、照合のたびにアンカーを置き直す。重複も競合もしない。

輸入しなかった内容：「再同期」ボタン（理由は上）。

## テストの実行結果

実行したテストは無い。この VM に Swift が無く、追加・変更したコードとテストはすべて未検証。構文は書いた箇所を目視で読み直した（スクリプトでの括弧の検査も許可されなかった）。

コンパイルが通るか特に不確かな箇所：

- `StageRenderer.swift`：`drawLayer` の中での描画（時計と名板の影）、`Path.addPath(_:transform:)` で歌詞シートの本文を1つの輪郭にまとめる所。
- `StageView.swift`：`.task(id:)` で操作層の期限を待つ所。
- テスト：`SongFollowTests.swift` の補助関数は `XCTestCase.run` と名前がぶつからないよう `drive` に変えてある。

## 実機で確かめる必要があること

- 曲が替わった時に、触らずに読み直すか。静かな曲や展開の大きい曲で、聞き直しが多すぎないか。
- 操作がタップで出て 5 秒で消えるか。消えている間、舞台だけになっているか。
- 待機時計・名板・歌詞シートの組みが Expo 版と同じに見えるか。長い歌詞のシートで描画が重くないか。
- 装飾（二重の枠、円、罫）とコンテキスト行（縦書きの左右）の位置。
- 起動直後、マイクの許可を待つ間の状態表示が `IDLE` になっているか。
- バックグラウンドから戻った時に、聴き取りが始まり直し、歌詞の位置が合うか。
- 通話などの割り込みのあと、聴き取りが戻るか。
- reduced motion を入れた時にメーターが止まるか。
- Watch の行送り（前回の確認事項）はまだ残っている。

## 次の推奨作業

1. `sh .work-notes/stages2/commit-stages2.sh` でコミットし、Codemagic でビルドと `swift test` を回す。今回は量が多いので、コンパイルエラーの手直しが1回は要ると見ておく方がよい。
2. 実機で上の項目を見る。
3. 字の描画の残り（濃淡グラデーション、アクセント行の色、縁取り、グローの追従、サージの色の混ぜ方）を、実機で Expo 版と見比べてから入れる。
4. 割り込み時の挙動を決める（Expo と同じく文言を出して止めるか、今の自動復帰のままにするか）。
