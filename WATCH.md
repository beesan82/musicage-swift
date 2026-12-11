# Watch コンパニオン

Apple Watch SE 3 の腕で MUSICAGE の状態（曲名・歌詞の現在行・音のメーター）を見るためのコンパニオンです。試作として始まり、iPhone 側の製品化（SPIKE.md §8）に合わせて歌詞行の送信まで実装済みです。
置き場所は Swift 版（このリポジトリ）です。Expo 版には触りません。

## 決まった事実（調査済み）

- Expo / React Native は watchOS をサポートしない。Watch 側はどのみち
  ネイティブ SwiftUI で書くことになるため、Swift 版に含めるのが素直。
- ShazamKit は watchOS 対応あり（SHSession: watchOS 8+、
  SHManagedSession: watchOS 10+）。Watch 単体認識は将来の選択肢として残る。
- Watch のマイクでも AVAudioEngine タップで RMS・3バンドは取れる。
  ただしフォアグラウンド前提で、手首を下げると止まりやすい。
- WatchConnectivity は状態同期と即時メッセージの通道で、
  20ms（50Hz）の特徴量ストリーム専用ではない。

## この試作の中身

| 側 | ファイル | 役割 |
| --- | --- | --- |
| 共通 | `Shared/WatchPayload.swift` | 送る値の型（特徴量フレーム／再生状態）。両ターゲットにコンパイルされる |
| iPhone | `App/MusicageSpike/Watch/PhoneWatchBridge.swift` | WCSession の iPhone 側。状態は updateApplicationContext＋届けば sendMessage、特徴量は sendMessage のみで約8回/秒に間引き |
| iPhone | `App/MusicageSpike/Stage/StageModel.swift` | 製品化で送信役はこちらへ移った。聴き取り開始で `listening`、認識ドロップと行の変化で `matched`（歌詞行つき）、停止で `idle` を送り、フレームも橋へ流す（間引きは橋側） |
| Watch | `Watch/MusicageWatchApp.swift` / `Watch/WatchSession.swift` / `Watch/WatchContentView.swift` | SwiftUI の小さい画面。名板＋歌詞1行（無ければ曲名/状態）＋3バンドの縦バーと RMS バー。届いた値は平滑化して表示 |

当初は ShazamKit 照合が無く、Watch に出るのは「聴き取り中／待機中」の
状態とメーターだけでした。2026-12-01 に照合を追加（SPIKE.md §7.2）し、
当たると `WatchNowPlaying(state: "matched", title, artist)` が届いて
曲名・アーティストが出るようになりました。
さらに同日の製品化（SPIKE.md §8）で、**歌詞の現在行も送るように
なりました**：iPhone 側が LRCLIB の同期歌詞で行を追うたびに
`lyricLine` を更新して送り、Watch 側は既存の実装どおり歌詞1行を
最優先で表示します。同期歌詞の無い曲では `lyricLine` は空で、
曲名・アーティストの名板表示になります。

音声そのものは送りません。Watch へ出るのは 0〜1 の特徴量4値と表示文字列だけです。

## Watch 単体スパイク（2026-12-02、SPIKE.md §8.9）

「2つのアプリを立ち上げるくらいなら iPhone で Expo 版を開いて終わり」という本人の指摘を受け、Watch だけで完結する形を試すスパイク。iPhone アプリを開かずに、腕のマイクで曲を読み取り、曲名と歌詞の現在行を腕に表示するまでを成立させるのが成功基準。アカンければ Swift 版ごと畳む判断材料になる。

| 側 | ファイル | 役割 |
| --- | --- | --- |
| Watch | `Watch/WatchStandaloneEar.swift` | 単体の耳（2026-12-11 から EarListener に変更、下記）。SHManagedSession で録音・照合（watchOS 10+、録音と署名生成はセッション側が担い、マイク許可もセッションがアプリの用途説明文で求める）。`results` の連続モードで聞き取り、一時的な noMatch は聞き取り継続、20秒で打ち切り（iPhone 側の照合タイムアウトと同じ）。当たれば media item を iPhone の EarListener と同じ読み方で取り出し、MusicageCore の LrclibClient で歌詞を引き、resolveLyrics＋歌詞時計で現在行を 250ms ごとに追う |
| Watch | `Watch/WatchContentView.swift` | 単体が動いている／結果を持っている間は単体側を優先表示（状態・曲名・現在行＋次行・診断の小行）。単体が待機のときは従来の iPhone フィード（歌詞行／曲名／メーター）がフォールバックで残る。「腕で読み取る」ボタンで開始、「止める」で中断、「閉じる」で結果を捨てて iPhone 表示へ |
| Watch | `Watch/MusicageWatch.entitlements` | iPhone 側（§8.8）と同じく `com.apple.developer.shazamkit` を Watch ターゲットにも宣言。Watch 側 App ID の App Service 有効化とセットで要る |
| Core | `Packages/MusicageCore` | watchOS 10 をプラットフォームに追加し、Watch ターゲットがリンク。現在行＋次行の窓（`Sync/LyricWindow.swift`）を追加（空テキスト行＝間奏を読み飛ばす小画面向け規則、単体テストつき） |

2026-12-03 の変更（SPIKE.md §8.10）。上の表の「20秒で打ち切り」「250ms ごとに追う」「ボタンで開始」は次のとおり変わった：
- ボタンは無い。アプリが前面にある間は自動で聞き取り、当たらずに 20 秒たつか失敗すると、5 秒おいて聞き直す。
- 最初の照合でセッションを止めず、後続の照合結果で再アンカーする（同じ曲で差が 1,000ms 以上の時だけ。別の曲なら曲ごと差し替え）。
- 現在行はタイマーで進めず、画面を描くたびにアンカーと時計（スリープ中も進む MonotonicClock）から計算する。
- 歌詞は曲ごとにアプリの起動中だけ覚える（LRU 64）。
- 腕が曲を持っていない間は、iPhone から届いた曲名・歌詞行・メーターを状態表示の下に出す。

2026-12-03 夜の変更（ビルド6の実機報告：Crown で文字盤に戻ってもマイク使用中の表示が消えない）：
- マイクを開けてよいかは `ListenPresenceGate`（MusicageCore、単体テストつき）が決める。前面（active）なら開ける。バックグラウンドは即座に閉じる。前面でなくなっただけ（inactive：手首を下げた、通知などが重なった、文字盤へ戻る途中）の時は 5 秒（`inactiveListenGraceMs`）だけ待って閉じる。以前は background の時だけ閉じ、inactive の間は無期限に開けたままだった。
- 閉じた後も、持っている曲と歌詞の位置は時計で進む。前面に戻ると新しいセッションを開き、最初の照合で再アンカーする（従来どおり）。
- セッションの準備中（`prepare()` の待ち）に画面を離れると、誰も持っていないセッションで録音が始まりうる経路があったので塞いだ。
- 画面の消灯そのものはアプリから止められない（watchOS にその API は無い）。Extended Runtime Session は用途が決められた種類（セルフケア、マインドフルネス、理学療法、スマートアラームなど）だけで、歌詞表示には当てはまらず、画面を点けたままにする働きも無いので使っていない。届くのは Watch の設定側（常にオン、スリープ解除の時間、時計に戻る）。

2026-12-05 の変更（ビルド9の実機報告：曲の途中で当たったのに、歌詞が最初の行のまま進まない）：
- 時刻のない歌詞（LRCLIB のレコードに plainLyrics しか無い曲）を、現在行・次行の枠に出すのをやめた。以前は先頭2行を止めたまま出していて、見た目が「1行目で止まった歌詞送り」と同じだった。今は「同期情報のない歌詞です」の小さい注記の下に全文を出し、Crown で送って読む。
- 時刻つきの歌詞では、行の下に曲の位置（例 `1:23`）を小さく出す。時計が曲のどこにいると考えているかの表示で、実機での切り分け用。
- 歌詞の引き方（`LrclibClient.lookup`、iPhone と共通）：`/api/get` の答えに時刻つきの行が無い時は `/api/search` も引き、曲名とアーティスト名が一致する時刻つきのレコードがあればそちらを使う。無ければ、または検索が失敗すれば、`/api/get` の答えのまま。
- 何を出すかは `LyricFollowSession.face(nowMs:)`（MusicageCore、単体テストつき）が決める。

2026-12-06 の変更（ビルド11がアーカイブの署名で失敗）：
- 上の表の `Watch/MusicageWatch.entitlements` から `com.apple.developer.shazamkit` を外した（iPhone 側の `App/MusicageSpike/MusicageSpike.entitlements` からも）。再発行したプロファイルにはこのキーが載らず、宣言していると手動署名のアーカイブが止まる。
- ShazamKit を使う許可は、両 App ID（`com.musicage.app.swift` と `.watchkitapp`）で ShazamKit App Service を有効にしておくことで得る。これは今までどおり要る。

2026-12-11 の変更（BRIEF16：読み取り中のビジュアライザー）：
- 腕の耳を SHManagedSession から、iPhone と同じ `EarListener`（MusicageEar）に替えた。AVAudioEngine の1本のタップから、ShazamKit の署名照合（SHSession、`startContinuousMatching`）と解析（EarAnalyzer：20ms ごとの RMS と3帯域）の両方へ流す。理由：SHManagedSession は自分で録音してレベルを出さないので、メーターを足すには同じマイクに2つ目の録音を並べることになり、それが動くと書いた資料が無い。
- 保った挙動：連続照合（最初の照合で止めず、後続の照合で再アンカー）、最初の照合だけ 20 秒で打ち切って 5 秒後に聞き直す、存在ゲート（前面の時だけマイクを開け、文字盤に戻ったら閉じる）、歌詞追従、コンプリケーションへのスナップショット発行。マイクの許可は EarListener が同じ用途説明文で求める。
- 読み取り中（`.listening`）だけ、「聴き取り中」の下に帯域メーターを出す。16本の縦バー（左が低域・中央が中域・右が高域、iPhone の足元 bars と同じ式）にピークの目盛りと、全体の音量（RMS）の細い線。値の計算は `WatchListenMeter`（MusicageCore、単体テストつき）。`.noMatch` の 5 秒待ちはマイクを閉じているので出さない。`.resolving` 以降（曲が決まった後）も出さない。
- 腕のメーターが出ている間は、iPhone フィードのメーターは重ねて出さない。
- 照合失敗の小行は「照合エラー: ドメイン コード」の形になった（以前は「ドメイン コード」だけ）。

割り切り（スパイクの範囲）：
- 前面で開いている間だけ聞き取れる。手首を下ろしてアプリが止まれば照合は止まり、最後の状態が画面に残る（従来の保持仕様と同じ）。
- ~~単体モードに音のメーターは無い（SHManagedSession は帯域レベルを公開しない）。メーターは iPhone フィード側だけ。~~ 2026-12-11 に解消（上記）。
- 歌詞は毎回 LRCLIB へ引きに行く（キャッシュなし）。オフセットは照合結果の predictedCurrentMatchOffset を使うので、曲の途中からでも現在行に同期する想定。
- 単体の結果はアプリが終了すると消える（永続化なし）。

## 文字盤のコンプリケーション（2026-12-05）

モジュラーの文字盤で MUSICAGE が選べなかったのは、Watch アプリにコンプリケーションが無かったためです。起動だけのランチャーを WidgetKit の拡張として足しました。

| 側 | ファイル | 役割 |
| --- | --- | --- |
| 拡張 | `WatchComplication/MusicageComplication.swift` | 文字盤に MUSICAGE を出す。円形（小さい枠）は高さの違う縦バー4本（アプリの帯メーターを模した図形 `MeterBars`、文字なし）、長方形（大きい枠）は縦バーと字間を空けた「MUSICAGE」、インラインは「MUSICAGE」の文字だけ。エントリは1つで更新しない。タップで Watch アプリが開くのは WidgetKit の既定動作 |
| 拡張 | `WatchComplication/Info.plist` | 拡張の種類（`com.apple.widgetkit-extension`）だけを書いたもの。名前とバージョンはビルド設定から足される |

- ターゲットは `MusicageWatchComplication`（バンドル ID `com.musicage.app.swift.watchkitapp.widgets`、watchOS 10.0）で、Watch アプリに埋め込まれます。
- 曲名や歌詞は出しません。アプリとデータを共有しないので、App Group も entitlements もありません。
- 色は決めていません。文字盤の色（tint）に任せます。
- ビルドと実機は未確認です。署名には、このバンドル ID の App ID とプロファイル（Codemagic の参照名 `musicage-swift-watch-complication-appstore`）が要ります。

### 曲名と歌詞の現在行を出す（2026-12-06）

上の「曲名や歌詞は出しません」「App Group も entitlements もありません」「エントリは1つで更新しない」は、この変更で次のとおり変わりました。

| 側 | ファイル | 役割 |
| --- | --- | --- |
| Core | `Packages/MusicageCore/Sources/MusicageCore/Sync/ComplicationSnapshot.swift` | 文字盤に出す状態の型（`ComplicationSnapshot`）、App Group の UserDefaults への読み書き（`ComplicationSnapshotStore`）、書くかどうかの判定（`needsWrite`）、タイムラインの生成規則（`complicationPlan`）。単体テストつき |
| Watch | `Watch/WatchStandaloneEar.swift` | 曲が変わった時、歌詞が引けた時、再アンカーした時、曲が終わった時にスナップショットを書き、書いた時だけ `WidgetCenter.shared.reloadAllTimelines()` を呼ぶ |
| 拡張 | `WatchComplication/MusicageComplication.swift` | スナップショットからタイムラインを作って表示する |
| 設定 | `Watch/MusicageWatch.entitlements` / `WatchComplication/MusicageComplication.entitlements` / `project.yml` | Watch アプリと拡張に App Group `group.com.musicage.app.swift` を付ける。iPhone アプリには付けない |

表示：

- 長方形：時刻つきの歌詞を追っている間は、小さい曲名の下に歌詞の現在行。最初の行が始まる前と、時刻つきの歌詞が無い曲は、曲名（下に小さくアーティスト名）。曲が無い時は従来のランチャー表示（縦バー＋MUSICAGE）。
- 円形：縦バーのまま。
- インライン：曲がある間は曲名、無い時は MUSICAGE。

行の送り方：

- スナップショットには、時刻つきの行の全部と、保存した瞬間の曲位置・保存時刻が入っています。拡張はそこから行ごとのエントリを作り、日付を「保存時刻＋（行の開始位置−保存時の位置）」にします。行が進むたびの書き込みや reload はありません。
- 空の行（間奏）にはエントリを作らず、直前の行を出したままにします（Watch アプリの画面と同じ規則）。同じ文言が続く行もエントリを増やしません。
- 最後の行の開始から 15 秒（`outroMs`）後に、ランチャー表示へ戻るエントリを置きます。
- エントリは1回のタイムラインで最大 60 件、15 分先まで。途中で切った時だけ、切った時刻に次のタイムラインを求めます（`.after`）。曲の残りが全部入った時は `.never` です。
- 時刻つきの歌詞が無い曲は、終わりが分からないので、曲名を最後の保存から 5 分（`complicationUnsyncedHoldMs`）で下げます。その後に同じ曲がまた聞こえれば、もう一度出ます。
- スナップショットが無い、読めない、曲の終わりを過ぎている時は、ランチャー表示のエントリ1つです。

共有するのは表示用の文字列と時刻だけで、音声は共有しません。文字盤に出るのは腕の耳（単体認識）が持っている曲で、iPhone から届いた曲名・歌詞行は出ません。

ビルドと実機は未確認です。署名には、App Group の登録と、Watch アプリ・拡張の2つの App ID での有効化、プロファイルの再発行が要ります（`codemagic.yaml` の手順7）。

## 検証状況

- **コンパイル確認済み（2026-12-01）。** Codemagic 初回ビルド（build 1、
  コミット `fb8026a`、所要5分）が全ステップ成功：XcodeGen のプロジェクト
  生成、署名付き IPA ビルド、Watch ターゲットを含む署名、App Store Connect
  へのアップロード（UPLOAD SUCCEEDED）まで通過。TestFlight への表示は
  Apple 側の処理待ち。
- **Watch 実機確認済み（2026-12-01）**：TestFlight から iPhone へ入れ、
  Watch アプリも導入。iPhone の「耳」タブを開始すると、Watch の
  3 バンド＋RMS バーが音に合わせて動くことを本人が確認した。
- 既知の癖：Watch の表示は iPhone から最後に届いた状態が残る。iPhone 側で
  耳を動かしていないと「聴き取り中」のまま固まって見える（Watch は表示専用で、
  耳は iPhone 側という分担どおり）。状態に鮮度を持たせるかは今後の判断。
- Watch が無い／ペアリングしていない iPhone では橋は無言で何もしない設計。

## 登録まわりの実施状況（2026-12-01 完了）

- Apple Developer：App ID `com.musicage.app.swift` と `com.musicage.app.swift.watchkitapp` を登録済み（Capabilities なし）。その前に最新の Program License Agreement への同意が必要で、本人がブラウザで同意した。
- App Store Connect：レコード「MUSICAGE Swift」（SKU musicage-swift、日本語、フルアクセス）作成済み。数値 Apple ID **6841056008** は `codemagic.yaml` の `APP_STORE_APPLE_ID` に反映し GitHub へ送信済み（コミット `fb8026a`）。
- プロファイル：Apple Developer で「MUSICAGE Swift App Store」「MUSICAGE Swift Watch App Store」（配布証明書 pocketagent-dist、2027-10-18 まで）を作成し、Codemagic の codemagic.yaml settings へ Fetch 済み（参照名 `musicage-swift-appstore` / `musicage-swift-watch-appstore`）。`xcode-project use-profiles` が iPhone 側と Watch 側の両方に当てるかは初回ビルドで確認。
- Codemagic：アプリ `musicage-swift`（app id 6b0d9ede5cda5e814e23f4e1）を追加済み。ワークフロー `ios-testflight` 検出済み。連携「Pocket Agent ASC」はチーム単位で有効。
- Codemagic の無料ビルド分は 2026-12-01 日中に回復（朝の時点では 501/500 で残量0だった）。初回ビルドは同日 21:30 開始・5分で成功し、App Store Connect へアップロード済み。
- TestFlight で iPhone に入れた後、Watch へのインストールは iPhone の Watch アプリ／TestFlight のアプリ詳細から行う。

## 次の判断

- 実機でメーターが腕で動くか、間引き（約8回/秒＋平滑化）で
  「メーターらしく」見えるかを見る（2026-12-01 に確認済み）。
- 二択の (a) 本編の認識結果を送る、は実施済み（曲名・アーティスト＋
  歌詞の現在行、SPIKE.md §8）。(b) Watch 単体の耳はスパイクとして
  実装済み（上記、2026-12-02）。残る確認はビルドと実機：
  iPhone アプリを開かずに Watch だけで読み取りが完走するか、
  マイク許可の出方、歌詞が腕の通信で取れるか、現在行の同期。
  結果次第で Swift 版を残すか畳むかを決める。
