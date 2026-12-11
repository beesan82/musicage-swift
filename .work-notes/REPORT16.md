# REPORT16 — Watch アプリの読み取り中ビジュアライザー

## やったこと

- Watch アプリで曲を読み取り中（`.listening`）の間、「聴き取り中／腕のマイクで聞いています」の下に帯域メーターを出すようにした。縦バー16本（左が低域、中央が中域、右が高域）、各バーの上にピークの目盛り、その下に全体の音量（RMS）の細い線、という形。
- そのために、腕の耳の方式を SHManagedSession から iPhone と同じ `EarListener`（MusicageEar）に替えた。AVAudioEngine の1本のタップから、ShazamKit の署名照合（SHSession）と解析（EarAnalyzer）の両方へ流す。
- 変更したファイル：
  - `Packages/MusicageCore/Sources/MusicageCore/Visualizer/WatchMeter.swift`（新規）：メーターの純粋な部分 `WatchListenMeter`。耳のフレーム（20ms ごと）から包絡線（立ち上がり 20ms・減衰 150ms、舞台と同じ）と無音判定（拍エンジンと同じく、レベルが `silenceRms` 未満で 500ms）を作り、描画ごとに iPhone の足元メーターと同じ式（`meterTarget`・`meterFollow`・`meterBandAt`・`meterShape`・`meterPeaksFrame`）でバーとピークを進める。フレームが 200ms 来なければ無音として扱い、バーは止まらずに基準の高さまで下がる。
  - `Packages/MusicageCore/Tests/MusicageCoreTests/WatchMeterTests.swift`（新規、14件）
  - `Packages/MusicageEar/Package.swift`：watchOS 10 を追加。
  - `Packages/MusicageEar/Sources/MusicageEar/EarListener.swift`・`EarMatcher.swift`：`#if os(iOS)` を iOS と watchOS に広げた。Watch 用に `startContinuousMatching(firstMatchTimeoutMs:...)` を追加（照合が当たっても止めず、後続の照合も返す。打ち切りは最初の照合まで、nil なら打ち切りなし。読めない照合は報告して続ける）。iPhone が使う `startMatching` の挙動は変えていない。
  - `Watch/WatchStandaloneEar.swift`：SHManagedSession を EarListener に置き換え、フレームをメーターへ送る。最初のフレームが届いた時点で照合を始める（エンジンが動いていないと照合を始められないため）。コールバックには実行ごとの番号を持たせ、閉じた後に遅れて届いたものは捨てる。
  - `Watch/WatchContentView.swift`：`ListeningMeterView` を追加。TimelineView で最大 30fps で描く。常時表示の減光中と「視差効果を減らす」がオンの時は、止まった基準の形で描く。腕のメーターが出ている間は、iPhone から届いたメーターを重ねて出さない。
  - `project.yml`：Watch ターゲットに MusicageEar を追加し、コメントを更新した。
  - `WATCH.md`：2026-12-11 の変更として追記。「単体モードにメーターは無い」の行は消し線にした。
  - `AutoRecognition.swift`：コメント1か所だけ（Watch の耳の名前）。
- 見た目は、コンプリケーションの MeterBars（角丸の縦バーを1本の基線に並べる）と iPhone の足元 bars（低→高の並び、バーごとに固定の高低差、bars-bold のピーク目盛り、名板の濃さ 0.85）を合わせた。高さは 26pt＋音量線で、「聴き取り中」の2行と同じ画面に収まる大きさにした。
- 歌詞画面（`.matched`）とコンプリケーションは変えていない。音声データは EarListener の外に出ない（扱うのは 0〜1 の4つの値だけ）。実在曲の曲名・歌詞はどこにも入れていない。

## 調査結果

### スパイク期の bars が消えた理由

競合で外したのでも、製品化で落としたのでもない。スパイク期（ビルド1）の Watch の bars は、もともと iPhone の耳が WatchConnectivity で送った特徴量で動いていた。腕で音を解析したことは一度もない。根拠：

- `.git/logs/HEAD` のコミット「Record Watch companion real-device verification (meters move with iPhone ear)」。
- WATCH.md の検証状況：「iPhone の『耳』タブを開始すると、Watch の 3 バンド＋RMS バーが音に合わせて動くことを本人が確認した」。
- SPIKE.md §8.9 と WATCH.md の割り切り：「単体モードに帯域メーターは無い（SHManagedSession は特徴量を公開しない）。メーターは iPhone フィード側のみ」。

その iPhone フィードのメーター（`meterBlock`）は今もコードに残っていて、腕が曲を持っておらず、iPhone アプリから何か届いている時だけ出る。Watch だけで使う普段の使い方では出ないので、「無くなった」ように見えていた。

なお、このセッションでは git コマンドが承認待ちで使えなかったため、履歴は `.git/logs/HEAD`（コミットの件名）と SPIKE.md・WATCH.md で確かめた。コミットの中身の差分は見ていない。

### 同時稼働できたか

確かめられていない。実機もコンパイラも無いので、試していない。SHManagedSession は録音を自分で持つ作りで、同じアプリの中で別の AVAudioEngine の入力と並べて動くと書いた Apple の資料は見つからなかった。iPhone 版でも、同じ理由（「自前で録音を始めてエンジンとオーディオセッションを取り合う」、SPIKE.md §7.2）で SHManagedSession を採らなかった経緯がある。

### 方式の選択理由

並べる方式（SHManagedSession＋別のタップ）ではなく、iPhone と同じ1本のタップに寄せた。理由は3つ。

1. マイクを使うのが1つだけになる。取り合いが起きる余地が無い。
2. iPhone の実機で動いている形そのもの。照合の読み方（shazamID、predictedCurrentMatchOffset とその代わりの matchOffset、MonotonicClock の時刻）も同じコードになる。
3. EarAnalyzer がそのまま使える。watchOS での可用性は Apple のドキュメント（JSON 版）で確認した：`AVAudioSession` の `.playAndRecord`・`.measurement`・`.mixWithOthers`・`setCategory(_:mode:options:)`・`setActive(_:options:)`、`AVAudioApplication.requestRecordPermission`（watchOS 10）、`AVAudioEngine.inputNode`／`AVAudioInputNode`（watchOS 4）、`AVAudioTime.seconds(forHostTime:)`、`SHSession.matchStreamingBuffer(_:at:)`（watchOS 8）、`interruptionNotification`。どれも watchOS が対象に入っていて、watchOS 向けの使用制限の注記も無かった。Accelerate（vDSP）は今回は調べていない（watchOS で使える前提）。

### 保った挙動

- 単体認識：連続照合。外れ（エラーなしの didNotFind）は続行、読めない照合は読み飛ばす、ShazamKit のエラーで失敗。
- 打ち切り：曲を持っていない実行の最初の照合だけ 20 秒。打ち切ったら `.noMatch` にして、5 秒おいて聞き直す（`autoListenWaitMs`）。
- 再アンカー：後続の照合を `LyricFollowSession` の規則に通す（同じ曲で差が 1,000ms 以上なら取り直す）。コードはそのまま。
- 歌詞追従：TimelineView で、描くたびにアンカーと時計から現在行を計算する。そのまま。
- 存在ゲート：`ListenPresenceGate` で前面の時だけマイクを開ける。閉じる時はエンジンを止め、タップを外し、オーディオセッションを手放す（EarListener の stop）。前面でない時は開かない最後の確認も残した。
- コンプリケーションのスナップショット発行：照合・歌詞の到着・曲の終わり・前面復帰の時に書く。呼ぶ場所は変えていない。
- マイク許可：以前はセッションが、今は EarListener が、同じ用途説明文で求める。

変わったこと：

- 照合失敗時の小行が「照合エラー: ドメイン コード」になった（以前は「ドメイン コード」だけ）。マイク拒否は「マイクの使用が許可されていません」、エンジンの起動失敗は「マイクを開始できませんでした」と出る。
- 照合の打ち切り 20 秒の数え始めが、セッションの準備完了から、最初の解析フレームが届いた時に変わった。

### 読み取り中に `.resolving` と `.noMatch` を含めるか

どちらも含めなかった。

- `.noMatch`（「分かりませんでした／もう一度聞き取ります」）：この 5 秒はマイクを閉じているので、バーを出しても何も聞いていない。動かないメーターを出すより、出さない方が画面として正直。聞き直しが始まれば `.listening` に戻ってバーが出る。
- `.resolving`（曲が決まって歌詞を探している間）：曲はもう確定しているので、「確定する前」というご要望の範囲から外れる。名板と「歌詞を探しています」だけの方が、確定したことが伝わる。

## 実行したテストと結果

- 実行していない。この VM には Swift のツールチェーンが無く、コンパイルもテストもできない。全部未検証。Codemagic の「Package tests on the macOS host」で `swift test`（MusicageCore・MusicageTypeset・MusicageEar）が走る。
- 追加したテスト：`WatchMeterTests` 14件。包絡線の立ち上がりと減衰、壊れた値と大きな間隔の扱い、何も聞こえない時の形、最初の描画は動かないこと、低域は左・高域は右に立つこと、1フレームで跳ばないこと、値が 0〜1 を外れないこと、音が下がった後もピークが残ること、無音の保持時間、最初から静かな部屋、フレームが途切れた時、リセット。期待値は手で計算して確かめた。
- 既存テストへの影響：Core は新規ファイルとコメント1か所だけ。MusicageEar は macOS では EarListener と EarMatcher がこれまで通り外れるので、既存の EarAnalyzerTests に影響は無いはず。
- Watch アプリと EarListener の watchOS ビルドは Codemagic のビルドで初めて確かめることになる。

## 実機で確かめる必要があること

1. 読み取り中にバーが音で動くか。低い音で左、高い音（シンバル、声の子音）で右が立つか。静かな部屋で基準の高さに寝るか。小さい画面で計器として読めるか（バーの太さ・間隔・ピーク目盛りが見分けられるか）。
2. 認識が今まで通り効くか。曲名と歌詞の現在行が出るか。曲の途中から読んでも行が合うか。
3. 再アンカーが起きるか。SHSession にバッファを流し続けた時に、同じ曲の照合をどのくらいの間隔で返すかは分からない。返さなければ、行が少しずつずれても直らない。行の下の曲位置（例 `1:23`）が実際の曲とずれていかないかを見る。
4. 文字盤に戻った時にオレンジのマイク表示が消えるか。Digital Crown で戻した時、手首を下ろした時、5 秒の猶予の後。
5. 初回のマイク許可ダイアログが用途説明文つきで出るか。拒否した時に「マイクの使用が許可されていません」と出るか。
6. Watch で音楽を再生している時（Watch のスピーカーや AirPods）に、読み取りを始めると再生が止まらないか（`.mixWithOthers` の効き）。
7. 電池と発熱。読み取り中は、20ms ごとの解析と最大 30fps の描画が加わる。
8. 失敗した時の小行の文言（`照合エラー: com.apple.ShazamKit 202` のような形）。

## 人にお願いすること

- `sh .work-notes/stages16/commit-stages16.sh` の実行（3コミット、push はしない）。stages15 のスクリプトが未実行なら、そちらを先に。新しい耳で認識が悪くなった時は、3つ目のコミット（Watch 側）だけを戻せば SHManagedSession の版に戻る。1つ目と2つ目は iPhone の動きを変えない。
- Codemagic でのビルドとテストの確認。watchOS 向けに MusicageEar をビルドするのは今回が初めて。
- 上の実機確認。特に 1・2・4。

## 次の推奨作業

- 実機の結果を見てから、メーターの見た目（本数、高さ、ピーク目盛りの有無）を詰める。数字は `WatchMeterConstants` と `ListeningMeterView` の定数にまとめてある。
- 再アンカーが起きない場合は、照合を一定間隔で取り直す（SHSession を作り直す）仕組みを足す。iPhone の 45 秒巡回と同じ考え方。
- `.noMatch` の待ちの間もマイクを開けたままにしてバーを出し続けるかは、実機で見た上での判断。開けたままにすると、マイク表示が途切れなくなる代わりに、待ちの意味が「照合だけ止める」に変わる。
- Watch に耳を寄せたので、iPhone から Watch へ送っている特徴量（`WatchFeatures`、約8回/秒）は、iPhone アプリが動いている時にしか意味が無くなった。残すか外すかを決める。
