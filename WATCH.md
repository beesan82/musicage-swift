# Watch コンパニオン試作

Apple Watch SE 3 の腕で「MUSICAGE っぽい何か」を見るための最小試作です。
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
| iPhone | `App/MusicageSpike/Ear/EarSpikeView.swift` | 「耳」タブの開始/停止で状態を送り、フレームを橋へ流す（間引きは橋側） |
| Watch | `Watch/MusicageWatchApp.swift` / `Watch/WatchSession.swift` / `Watch/WatchContentView.swift` | SwiftUI の小さい画面。名板＋歌詞1行（無ければ曲名/状態）＋3バンドの縦バーと RMS バー。届いた値は平滑化して表示 |

今のスパイクには ShazamKit 照合が無いので、Watch に出るのは
「聴き取り中／待機中」の状態と、iPhone の耳が拾った音のメーターです。
曲名・歌詞1行の表示枠は型と画面だけ先に用意してあり、
本編で認識が入った時点で `WatchNowPlaying` を送ればそのまま出ます。

音声そのものは送りません。Watch へ出るのは 0〜1 の特徴量4値と表示文字列だけです。

## 未検証（重要）

- **コンパイル未確認。** この環境に Xcode / Swift が無いため、他のスパイクと
  同じく初回クラウドビルドで初めて確かめます。特に XcodeGen の watch
  ターゲット生成、スキームへの組み込み、署名まわりは実ビルド待ちです。
- Watch が無い／ペアリングしていない iPhone では橋は無言で何もしない設計で、
  iPhone 単体のスパイクの挙動は従来どおりのはずです（これも実機確認待ち）。

## 佐事の手作業（初回ビルドの前に追加で要るもの）

SPIKE.md の手作業に加えて、Watch 用に次が要ります。

1. Apple Developer で App ID を作る：`com.musicage.app.swift.watchkitapp`
2. その ID の App Store プロファイルを作り、Codemagic の
   Code signing identities で Fetch する（`xcode-project use-profiles` が
   iPhone 側と Watch 側の両方に当てる想定。当たらなければ yaml 側の調整が要る）
3. TestFlight で iPhone に入れた後、Watch へのインストールは
   iPhone の Watch アプリ／TestFlight のアプリ詳細から行う

## 次の判断

- 実機でメーターが腕で動くか、間引き（約8回/秒＋平滑化）で
  「メーターらしく」見えるかを見る。
- 良ければ次は二択：(a) 本編の認識結果（曲名・歌詞1行）を送る、
  (b) Watch 単体の耳（マイク＋その場メーター、余力で SHManagedSession）。
