# REPORT12 — Expo版の「45秒巡回」の輸入

iPhone 側の追従に、Expo acc7be9 と同じ 45 秒の巡回を入れました。Watch 単体には入れていません（理由は下）。この VM には Swift の道具が無く、スクリプトの実行も管理設定で止められたため、ビルドもテストもまだ通していません。期待値は手で追って確かめてあります。

## 1. 棚卸し

### iPhone（iPhone 駆動の追従）

- 追従の本体は `Packages/MusicageCore/Sources/MusicageCore/Recognition/SongFollow.swift` の `SongFollower`。BRIEF2/3 で `songFollow.ts` を移したもので、確かな合図（音の戻り・アウトロ）、推測の合図（短い隙間・音の変化・アウトロ後の続き）、Swift 独自の未確定リトライ（5 秒）を持っています。巡回はありませんでした。
- 呼び出しは `App/MusicageSpike/Stage/StageModel.swift` の `tick()`（50ms ごと）。合図が出ると `RecognitionController.recognize()` で1回照合します。
- 照合は1回ずつの使い切りです。`EarListener.beginMatch` が毎回 `SHSession` を作り、`sessionDidFind` で一致したら `endMatch()` で閉じます（`Packages/MusicageEar/Sources/MusicageEar/EarListener.swift:298-370`）。つまり、合図が出ない限り次の照合は起きません。Expo と同じ構造で、隙間なしに次の曲へ移ると、ボタンが無い分 Expo より悪く、ずっと前の曲のままになります。
- → **巡回を足した。**

### Watch 単体（WatchStandaloneEar）

- `Watch/WatchStandaloneEar.swift` は `SHManagedSession` を連続モードで開き、最初の一致の後も閉じません（ヘッダーの「Following the line」の節と `run(session:)` の `for await result in session.results` ループ、279-312 行）。後の一致はどれも `handle(_:)` → `LyricFollowSession.observe` に通り、別の曲なら `.trackChanged` で曲を差し替えて歌詞を引き直します（356-377 行）。
- セッションが自分で終わった時（エラーなど）は、`autoListenWaitMs` で 5 秒後に開き直します（316-322 行）。
- 聞き直しの間隔は ShazamKit 任せで、Apple は間隔を公開していません。ただ、構造としては継続的に照合し続けているので、「合図が無いと聞き直さない」という巡回が埋める穴はありません。
- → **巡回は足さない。** 対称にするためだけに足すと、連続セッションの上に2本目の照合を重ねることになります。

## 2. 実装の要点

### SongFollow.swift

- 定数 `followPatrolMs = 45_000`（Expo の `FOLLOW_PATROL_MS`）を追加。上限は既存の `followMaxIntervalMs = 480_000`（`FOLLOW_MAX_INTERVAL_MS`）をそのまま使います。
- `FollowCue.patrol`（rawValue `"patrol"`）を追加。
- `SongFollowInput` に `answers: Int` を追加しました。既定値 0 なので、既存の呼び出しはそのまま通ります。
- 中身は Expo の `songFollow.ts` を1行ずつ写しています。`lastMatchAtMs`・`patrolMs`・`wasRecognizing`・`seenAnswers` を持ち、照合中と照合が終わった瞬間に `lastMatchAtMs` を更新します。照合が終わった時に `answers` が動いていれば 45 秒に戻し、動いていなければ倍にします（8 分で頭打ち）。曲の確定（`startOver`）、推測の合図、確かな合図（Swift の未確定リトライを含む）でも数え直します。無音・照合中・無効・曲なしでは巡回しません。
- 推測の合図の間隔（30 秒〜8 分）、pending 30 秒、settle 20 秒は触っていません。巡回は推測の上限の外を走ります。
- `isGuess` は巡回では false のままです（推測の上限の対象ではないため）。代わりに `asksAboutTheSongOnStage`（推測または巡回なら true）を足しました。

### answers の数え方（RecognitionController.swift）

- Expo は `MusicageApp.tsx` で、認識状態に新しい `result` オブジェクトが入った回数を数えています。Swift の `LyricResult` は値型で同一性が無いため、値の比較では「同じ曲の再アンカー」と「何も起きていない」を確実には区別できません。
- そこで `RecognitionController` に `public private(set) var answers` を置き、結果を作る場所で数えることにしました。`useEarRecognition.ts` で新しい `result` を作る4か所と同じ場所です。
  - 同じ曲の再アンカー
  - キャッシュ済みの曲の確定
  - LRCLIB の取得が成功した確定
  - LRCLIB の取得が失敗した `lyricsUnavailable`（aborted 以外）
- 時間切れ、照合失敗、照合開始の失敗、取り消し、aborted では数えません。Expo がこれらで `s.result` をそのまま使い回すのと同じ扱いです。
- 数を増やしてから `setState` するので、`onStateChange` から呼ばれる `tick()` にも新しい数が渡ります。

### StageModel.swift

- `follower.push` に `answers: controller.answers` を渡すようにしました。
- Swift 独自の注意点が1つあります。`followTrackId()` は「retryable な結果で、推測で始めた照合ではない」時に曲を未確定とみなし、5 秒リトライに回します。巡回が答えなしで終わった時もこれが働くと、曲が未確定になって 5 秒ごとの再照合が始まり、倍々に延ばす意味がなくなります。そこで `guessTrackId` を立てる条件を `cue.isGuess` から `cue.asksAboutTheSongOnStage` に変え、巡回で失敗しても曲は確定のまま、という扱いにしました。

### その他

- `SPIKE.md` の棚卸し表（自動追従の行）に、巡回の輸入と Watch に入れていない理由を1文足しました。
- Watch 側のコードは変えていません。

## 3. テスト

### 移植・追加したテスト

`SongFollowTests.swift` に `SongFollowPatrolTests` を新しく作りました。トラック ID はどれも架空（t1・t2）です。

acc7be9 の巡回ケース（8件と定数確認1件）：

- `testThePatrolIntervalIsTheExpoValue`（45 秒・8 分）
- `testAnotherTrackStartingWithNoGapAndTheSameSoundIsFoundWithinOnePatrolInterval`
- `testTheFirstPatrolComesOneIntervalAfterTheConfirmationNotBefore`（合図なしで 45 秒後に聞く／45 秒未満では聞かない）
- `testWhileTheSameSongKeepsBeingFoundItAsksOncePerIntervalFromTheEndOfTheLastMatch`（答えが返る間は延びない）
- `testMatchesThatEndWithoutAnAnswerDoubleTheWaitUpToTheCeiling`（90 秒・180 秒・360 秒・480 秒・480 秒）
- `testAnAnswerBringsTheWaitBackToTheBaseInterval`
- `testAMatchAskedForByHandPushesThePatrolBack`（Swift にボタンは無いので、他の合図による照合として説明）
- `testItDoesNotAskDuringSilenceWhenDisabledOrWithoutASong`
- `testASignOfAChangeIsStillActedOnBetweenPatrols`

Swift 側で足した分：

- `testItDoesNotAskWhileAMatchIsUnderWay`（照合中は聞かず、45 秒は照合の終わりから数える）
- `testWithTheRetryRuleUnansweredPatrolsStillBackOff`（未確定リトライ付きの追従でも倍々になり、リトライは出ない）
- `testAfterTheRetryRuleFindsASongTheFirstPatrolComesOneIntervalLater`

既存のケースの調整：

- Expo が acc7be9 で `signs()`（巡回を除いた合図）に包んだ6件を、同じように包みました（短い休みは隙間ではない、シフトの報告、カウントのやり直し、アウトロの倍々、休みの多い曲、待ちすぎた推測は忘れる）。休みの多い曲には、巡回を含めても「5＋10分÷45秒」件以下、という Expo の追加の確認も入れています。
- `testTheCuesSortIntoSureReasonsAndGuesses` に、巡回が `isGuess` ではなく、`asksAboutTheSongOnStage` は true になる確認を足しました。

`RecognitionTests.swift` の `RecognitionControllerTests` に2件を足しました。

- `testAnswersCountEveryNewResultAndNothingElse`（LRCLIB 経由の確定、再アンカー、キャッシュからの確定で増え、時間切れ・失敗・開始失敗・取り消しでは増えない。`onStateChange` の時点で数が増えていることも確かめる）
- `testALyricsFailureIsStillAnAnswer`

Expo の `MusicageApp.test.tsx` に足された画面レベルのテスト（音を流し続けると 45 秒後に `recognize` が呼ばれる）は移していません。Swift の `StageModel` はアプリターゲットにあり、テストターゲットが無いためです。同じ中身は追従の単体テストで押さえています。

### 実行結果

- **未実行。** この VM には `swift`・`xcodebuild` が無く、Python のスクリプト実行も管理設定で止められました。
- テスト関数の数は、追加後に 553 件（MusicageCore 537・MusicageTypeset 11・MusicageEar 5）です。今回 14 件増えました。grep で `func test` を数えた値で、実行した件数ではありません。
- 代わりに、新しい巡回テスト12件と、巡回の影響を受ける既存テスト（隙間・シフト・アウトロの倍々・待ちすぎた推測・無音・新しい曲・同じ曲の取り直し・未確定リトライ）について、追従のコードを1フレームずつ手で追い、期待値と合うことを確かめました。答えなしの倍々は、巡回が 45,020ms・155,020ms・355,020ms・735,020ms・1,235,020ms・1,735,020ms に出て、待ちが 90/180/360/480/480 秒になります。
- 同じ確認を機械で回すための `.work-notes/stages12/simulate_patrol.py` を残しました。Swift の `SongFollower` と `AutoRecognitionTrigger` を1行ずつ写したモデルに、`SongFollowTests` と `SongFollowPatrolTests` のうち、追従の振る舞いを見るケース32件（既存21件・巡回11件。定数と合図の分類のテストは除く）を通すものです。これも未実行です。
- 本当の確認は Codemagic の「Package tests on the macOS host」（`swift test --package-path Packages/MusicageCore`）か、手元の Mac での実行になります。

## 4. コミット

- `.work-notes/stages12/commit-stages12.sh`（メッセージは `msg-1.txt`）。6ファイルを1コミットにまとめます。
  - `SongFollow.swift`
  - `RecognitionController.swift`
  - `SongFollowTests.swift`
  - `RecognitionTests.swift`
  - `StageModel.swift`
  - `SPIKE.md`
- stages11 までのスクリプトが未実行なら、そちらを先に走らせてください。
- 先に `python3 .work-notes/stages12/simulate_patrol.py` を走らせて、最後が「32/32 passed」になることを確かめておくと安心です。

## 5. 実機で確かめること

- 隙間なしで次の曲へ移るプレイリスト（DJ ミックスやクロスフェード）で、45 秒＋照合時間くらいのうちに曲名と歌詞が替わるか。
- ShazamKit が知らない音（会話、環境音）を流し続けた時に、照合の間隔が延びていくか（設定シートの「追従の合図: patrol」が出る間隔で見られます）。
- 巡回で同じ曲が返った時に、行が飛んだりちらついたりしないか（再アンカーだけのはずです）。
