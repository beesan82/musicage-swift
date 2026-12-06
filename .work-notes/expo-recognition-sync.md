# Expo 版 MUSICAGE「認識ループ」と「同期歌詞」仕様メモ（Swift 移植用）

調査日: 2026-12-01。対象は Expo 版 `~/workspace/projects/musicage`（読み取りのみ）。
正本ファイルは `src/recognition/`、`src/sync/`、`modules/expo-musicage-ear/`。
配線（呼び出し側）は `src/app/MusicageApp.tsx` と `src/app/useStageSource.ts`、
エラー文言の一部は `src/audio/useNativeEar.ts` と `src/components/RecognitionControls.tsx` にある。
判断の経緯は `docs/superpowers/reports/2026-11-03-phase2-progress.md`（以下「phase2 進捗」）。

全体像（1 回の認識）:

```
[耳: startListening で常時聴取・特徴量 20ms]
  → recognize()（手動ボタン or 自動再認識トリガ）
  → ネイティブ listenForMatch(20_000ms) … ShazamKit SHSession にタップ音声を流す
  → onRecognition イベント（trackId/title/artist/offset/照合時刻）
  → phase = resolving_lyrics → LRCLIB lookup（/api/get → 404 等で /api/search）
  → resolveLyrics で LyricResult 化（timestamped / plain / instrumental / lyrics_unavailable）
  → anchor（LyricAnchor）を起点に単調時計で再生位置を推定し、50ms ティックで現在行を決める
```

プライバシー上の不変条件（AGENTS.md / 設計書由来、移植でも守る）:
- 音声を端末の外に送らない。外に出るのは ShazamKit のフィンガープリントだけ。
- LRCLIB に送るのは曲名・アーティスト・アルバム名だけ（長さは送らない。比較にだけ使う）。
- ネイティブ→アプリのイベントに音声バッファや ShazamKit の生オブジェクトを入れない（スカラーのみ）。
- 「同期歌詞」などのラベルを描かない。同期の確信が無いときは行を追わず idle 構成に落ちる。

---

## 1. 認識の状態遷移

### 1.1 状態（phase）の名前一覧

`src/recognition/types.ts` の `RecognitionPhase` と `RecognitionViewState`:

```ts
type RecognitionPhase = 'idle' | 'listening' | 'resolving_lyrics' | 'error' | 'unavailable';

interface RecognitionViewState {
  phase: RecognitionPhase;
  result: LyricResult | null;   // 直近の確定結果（失敗しても保持される）
  message: string | null;       // 利用者向け文言（recognitionCopy.ts）
  retryable: boolean;
}
```

- `idle`: 初期状態・確定後・失敗後の待機状態。失敗は「phase は idle のまま、message + retryable=true」で表すのが現行の実態。
- `listening`: `listenForMatch` 実行中（ShazamKit 照合中）。
- `resolving_lyrics`: 照合成功後、LRCLIB 取得中。
- `error`: **型にはあるが現行コードは一切セットしない**（`useEarRecognition.ts` 内に `phase: 'error'` の代入なし）。`RecognitionControls` は `phase === 'error'` の場合も再試行ラベルにする防御分岐だけ残っている。Swift 移植では「失敗 = idle + message + retryable」で統一してよい（error は互換のため残しても未使用）。
- `unavailable`: recognizer が null のとき固定で返す状態（Expo Go 等、ネイティブモジュールが無い環境）。`message = RECOGNITION_COPY.unavailable`（「Development Build でのみ曲を読み取れます。」）、`retryable = false`、ボタンは無効。

UI 側の見え方（`MusicageApp.tsx` / `RecognitionControls.tsx`）:
- ステータス表示: phase `listening` → `MATCHING`、`resolving_lyrics` → `LYRICS`、それ以外は耳の状態（`LISTENING` / `MIC OFF` / `MIC ERROR` / `IDLE`）。ドットは照合中だけ ringed。
- ボタンラベル: `listening` → 「聴き取り中…」（押すとキャンセル）、`resolving_lyrics` → 「歌詞を探しています…」（無効）、message がある / 結果が `not_recognized` → 「もう一度読み取る」、通常 → 「曲を読み取る」。`unavailable` と `resolving_lyrics` ではボタン無効。

### 1.2 定数（値ごと）

| 定数 | 値 | 出典 |
| --- | --- | --- |
| `MATCH_TIMEOUT_MS` | `20_000`（20 秒） | `useEarRecognition.ts`。`recognize()` が `listenForMatch(MATCH_TIMEOUT_MS)` に渡す |
| `SILENCE_REARM_MS` | `4_000`（4 秒） | `autoRecognition.ts`。無音がこの長さ続くと自動再認識が再装填（armed）され、idle 復帰判定にも使う |
| 拍エンジンの無音ホールド `SILENCE_HOLD_MS` | `500` ms | `src/beat/beatEngine.ts`。RMS が `SILENCE_RMS` 未満の状態が 500ms 続いて初めて `silence = true` |
| `SILENCE_RMS` | `0.018` | `src/beat/types.ts`。無音判定の RMS 閾値（特徴量は −72〜−12 dBFS を 0..1 化した値） |
| `OUTRO_MS` | `15_000`（15 秒） | `src/sync/lineScheduler.ts`。最終行開始 + 15 秒で「曲が終わった」扱い |
| スケジューラのティック間隔 `SCHEDULER_INTERVAL_MS` | `50` ms | `useStageSource.ts` |
| 拍の React 公開間隔 `BEAT_PUBLISH_MS` | `60` ms | `useStageSource.ts`。自動再認識トリガの評価もこの周期（拍 state の変化時） |
| 歌詞キャッシュ上限 `LYRICS_CACHE_LIMIT` | `64` 件（LRU） | `lyricsCache.ts` |
| LRCLIB 長さ許容差 `SEARCH_DURATION_TOLERANCE_MS` | `3_000` ms | `lrclibClient.ts`（§2.2） |
| 行切替の拍合わせ `ALIGN_WINDOW_MS` / `LANDING_WINDOW_MS` | `80` ms / `250` ms、最小拍信頼度 `0.5` | `lineScheduler.ts`（§2.4） |
| 自動再認識の既定値 `autoRecognize` | `true`（設定 `Settings.autoRecognize`、永続化あり） | `src/settings/settingsStore.ts` |

### 1.3 遷移の条件

正本は `useEarRecognition.ts`（フック。Swift ではコントローラ相当）。

開始:
- `recognize()`: recognizer が null、または実行中の試行（attempt）がある場合は何もしない（二重起動防止）。試行は単調増加 ID + `AbortController` の組で管理する。
- 呼ぶと phase → `listening`、message クリア、retryable=false。ネイティブ `listenForMatch(20_000)` を呼ぶ。
- `listenForMatch` の Promise が reject したら（＝ネイティブ関数自体の失敗）: phase → `idle`（**前の result は保持**）、message = `match_failed` 文言、retryable=true。

確定（`onRecognition` イベント受信時）:
- ガード: 受信時点で「生きている試行がある」かつ「耳の状態が `listening`」でなければイベントを捨てる（キャンセル後・聴取停止後の遅いイベント対策）。
- 同じ曲の再錨: 現在の result が `timestamped` で `trackId` が同じなら、LRCLIB を引かず **anchor だけ差し替えて** phase → `idle`（§2.3 の再錨）。
- セッションキャッシュ命中（§2.5）: LRCLIB を引かず、キャッシュのレコード + 新しい anchor で `resolveLyrics` し phase → `idle`。
- それ以外: phase → `resolving_lyrics` にして LRCLIB lookup。成功したらレコードをキャッシュへ入れ、phase → `idle`、result = `resolveLyrics(track, record, anchor)`。
- LRCLIB が `LrclibRequestError`（`aborted` 以外）で失敗: phase → `idle`、result = `{ kind: 'lyrics_unavailable', track }`（**曲自体は確定として名板を出す**）、message = `lyrics_failed` 文言、retryable=true。失敗はキャッシュに入れない（次回再認識で再取得する）。
- LRCLIB が `aborted`（キャンセル等）: phase だけ `idle` に戻し、result / message は触らない。

キャンセル:
- `cancel()`: 試行の `AbortController` を abort し、ネイティブ `cancelMatch()` を呼ぶ。phase が `listening` / `resolving_lyrics` なら `idle` に戻す（result は保持）。
- 耳の状態が `listening` から外れたら自動で `cancel()`。アンマウント時も `cancel()`。

### 1.4 エラーコードと UI 上の扱い

ネイティブ→アプリのエラーコードは 6 種（`EarErrorCode`、§3）。認識フックが扱うのは照合系の 3 種だけ:

| コード | 発生源（Swift） | 認識フックの扱い | 文言（`recognitionCopy.ts`） |
| --- | --- | --- | --- |
| `match_timeout` | `listenForMatch` のタイマ満了（20 秒） | 試行終了。phase → `idle`、**前の result 保持**、retryable=true。進行中の LRCLIB 要求も abort | 「曲が分かりませんでした。スピーカーに近づけてもう一度。」 |
| `match_failed` | ShazamKit `didNotFindMatchFor` で error ≠ nil | 同上 | 「曲の照合に失敗しました。通信を確認してもう一度。」 |
| `invalid_match` | マッチに mediaItem が無い / `shazamID` が空 / offset が有限でない・負 | 同上。また JS 側マッピング（`mapNative.ts`）で trackId 空・offset 異常のイベントも `invalid_match` に変換 | 「曲の位置を読めませんでした。もう一度。」 |

注意（phase2 進捗の既知事項）: ShazamKit の `didNotFindMatchFor` で **error == nil は一時的なミスとして扱い、照合を続ける**（エラーにしない）。タイマだけが timeout を決める。

認識フックが無視するコード（耳＝聴取側 `useNativeEar.ts` が扱う）:

| コード | 扱い |
| --- | --- |
| `microphone_denied` | `startListening` 中（requesting）なら耳の状態 → `denied`（UI は `MIC OFF`）。認識 phase は触らない |
| `audio_setup_failed` | 耳の状態 → `error`、文言「マイクを開始できませんでした。もう一度試してください。」を表示し、ネイティブを `stopListening` してから再試行可能にする |
| `interrupted` | 同上。文言「通話などで音声が中断しました。もう一度試してください。」 |

LRCLIB 側のエラー種別（`LrclibRequestErrorKind`）: `aborted` / `http` / `malformed` / `network` / `rate_limited`（429。`Retry-After` 秒を保持するが現行 UI は使わない）。UI 上は §1.3 のとおり `aborted` 以外すべて `lyrics_failed` 文言（「歌詞を取得できませんでした。もう一度。」）+ `lyrics_unavailable` 結果に落とす。**404 はエラーではなく「レコードなし」**（§2.2）。

その他コピー（`recognitionCopy.ts`、舞台側の小注記）:
- `unavailable`: 「Development Build でのみ曲を読み取れます。」
- `lyrics_unavailable`: 「歌詞が見つかりませんでした」
- `lyrics_unsynced`（plain のとき）: 「時刻つきの歌詞が見つかりませんでした」
- `lyrics_plain_sheet`（歌詞シート下）: 「同期情報のない歌詞です」
- `instrumental`: 「歌のない曲として登録されています」

### 1.5 「曲が終わった／外れた」判定と再認識のタイミング

判定は2系統ある。どちらも「音が鳴っているか」と「歌詞時計がどこか」の組み合わせ。

(a) 曲の終わり（アウトロ）— `isPastOutro`（`lineScheduler.ts`）:
- 条件: `positionMs > 最終行の startMs + OUTRO_MS(15_000)`。再生位置は §2.3 の歌詞時計。
- 効果1（舞台）: スケジューラが index −1（空行）を返し、舞台は idle 構成に戻る。
- 効果2（再認識）: `pastOutro` が false→true に立ち上がるエッジで、かつ無音でなければ自動再認識が発火する（下記トリガの `outroEdge`）。

(b) 針を上げた／音が止んだ（無音）— 舞台側（`useStageSource.ts`）:
- 拍エンジンの `silence`（RMS < 0.018 が 500ms 継続）が立ってから `SILENCE_REARM_MS`（4 秒）無音が続くと「room quiet」。
- 効果: 同期行は idle 行（index −1）に落ち、unsynced の名板／歌詞シートも idle（曲名 caption つき）に譲る。音が戻れば歌詞時計の位置から再開する（anchor は不変なので、止まっていた間も時計は進んでいる前提。マイク停止中も同様に時計は進み続ける＝phase2 進捗で「所有者が選んだ状態として許容」）。
- 物音が 1 フレームでも入れば無音タイマはリセットされる（テストで担保）。

自動再認識トリガ（`autoRecognition.ts` の `createAutoRecognitionTrigger`、純粋な状態機械）:
- 入力: `{ nowMs, silence, pastOutro, hasResult, recognizing, enabled }`。評価は拍 state が変わるたび（最大 60ms 周期）。
- 発火式: `enabled && !recognizing && (soundReturned || outroEdge)`。
  - `soundReturned` = `armed && 前回 silence && 今回 !silence`（無音→有音の立ち上がり）。
  - `outroEdge` = `pastOutro の立ち上がり && !silence`。armed は不要（phase2 進捗 Ruling 3: アウトロ発火は無音発火と独立。代償として曲の終わりに認識が 1 回余分に走りうる）。
  - `armed` の立て直し: 無音が `SILENCE_REARM_MS` 続く、または `hasResult == false`（結果が無い間は常時 armed。起動直後に音楽が鳴っていれば最初の音で発火する）。
  - 発火したら `armed = false`（同じ音の継続では再発火しない）。
- `enabled` の実条件（`MusicageApp.tsx`）: 設定ロード完了済み && `settings.autoRecognize`（既定 true）&& 耳が native && 耳の状態が `listening`。**設定ロード前は発火させない**（保存済み「オフ」が既定「オン」に上書きされる事故防止。Ruling 10）。
- 起動直後の特例（Ruling 11）: 最初の可聴フレーム（RMS ≥ `SILENCE_RMS`）が来るまで舞台側は無音扱いにし、起動直後の誤発火を防ぐ。
- 失敗後の再試行はタイマではなく「次の無音→有音エッジ」待ち（テストで担保）。

認識確定の演出フック（移植時に一緒に写す価値あり）: 新しい `trackId` の確定で 1 回だけ「ドロップ」演出が発火する（`useStageSource.ts`）。同じ trackId の再錨・再認識では発火しない。結果→idle を挟んでも同じ曲では発火しない。

---

## 2. 同期歌詞

### 2.1 LRCLIB へのリクエスト形式（`lrclibClient.ts`）

共通:
- メソッドは GET のみ。全リクエストにヘッダ `Lrclib-Client: MUSICAGE/0.1 (personal-use Expo client)` を付ける。
- キャンセルは `AbortSignal` を fetch に渡す。
- ステータス処理: `404` → 「なし」（エラーにしない）。`429` → `rate_limited` エラー（`Retry-After` ヘッダを秒で保持）。その他非 2xx → `http`。JSON パース失敗 → `malformed`。fetch 自体の例外 → `network`（abort 時は `aborted`）。

第1段・完全一致: `GET https://lrclib.net/api/get`
- パラメータ: `track_name`（必須）, `artist_name`（必須）, `album_name`（album があるときだけ）。
- レスポンス検証: オブジェクトで `instrumental` が boolean、`syncedLyrics` / `plainLyrics` が string|null|undefined、`id` が有限数なら recordId。形が違えば `malformed` エラー。
- 長さ照合: 曲の長さが判明していて、レコードの `duration`（秒）と `SEARCH_DURATION_TOLERANCE_MS`（3 秒）を超えて違えば「別録音」とみなし、第2段へ落とす（長さ未報告のレコードはそのまま採用）。

第2段・検索フォールバック: `GET https://lrclib.net/api/search`（404 のとき、または第1段が長さ不一致のとき）
- パラメータ: `track_name` のみ +（artist が空でなければ）`artist_name`。album は送らない。
- 候補の選定 `pickSearchCandidate`:
  - 使える候補 = 歌詞ランク > 0 のもの。ランク: 同期歌詞あり = 3、平文のみ = 2、instrumental = 1、なし = 0。
  - 曲の長さが判明している場合: 候補の `duration` との差が 3 秒以内のものだけを対象に、差が最小のもの（同差ならランク高→検索順）。
  - 長さ不明の場合: 正規化した曲名・アーティストが**両方完全一致**する候補だけ（同点はランク高→検索順）。
  - 名前正規化 `normalizeName`: NFKC → 小文字化 → 括弧書きサフィックス（`(Remastered)` 等。名前全体が括弧の場合を除く）を除去 → 空白・句読点・記号を全除去。音訳はしない（カタカナ表記とラテン文字表記は一致しない）。
- どちらでも見つからなければ `null` ＝歌詞なし（`lyrics_unavailable` 行き）。

### 2.2 結果への落とし方（`resolveLyrics.ts`）

LRCLIB レコード → `LyricResult` の優先順位は固定:

1. レコードなし（null）→ `{ kind: 'lyrics_unavailable', track }`
2. `instrumental == true` → `{ kind: 'instrumental', track }`
3. `syncedLyrics` を LRC パースして 1 行以上 → `{ kind: 'timestamped', track, lines, anchor }`
4. `plainLyrics`（無ければパース済み行のテキスト連結）が空でない → `{ kind: 'plain', track, text }`
5. それ以外 → `{ kind: 'lyrics_unavailable', track }`

### 2.3 LRC のパース規則（`lrc.ts` の `parseLrc`）

- 行分割は `\r\n` / `\n`。
- タイムスタンプ正規表現: `\[(\d+):(\d{2})(?:\.(\d{1,3}))?\]`（分: 任意桁、秒: 2 桁、小数部: 1〜3 桁をミリ秒へ右詰め＝`.5` は 500ms）。秒が 60 以上は無効として捨てる。
- 1 行に複数タイムスタンプがあれば、タイムスタンプごとに 1 行ずつ生成（リフレインの繰り返し表記対応）。
- テキストはタイムスタンプとメタデータタグ（`\[[a-zA-Z]…\]`、例 `[ti:]`, `[ar:]`, `[offset:]`）を取り除いて trim。**`[offset:]` は解釈しない**（値を使った補正は無い）。
- 空テキストの行も残す（間奏の印として `isEmpty` で扱う）。
- 最後に `startMs` 昇順で安定ソート（同点は出現順）。
- 出力型: `LyricLine { startMs: number; text: string }`。

### 2.4 再生位置の推定と現在行

アンカー（`src/sync/lyricClock.ts`、16 行しかない中核）:

```ts
interface LyricAnchor { offsetMs: number; anchoredAtMonotonicMs: number; }
songPositionMs(anchor, nowMonotonicMs) = anchor.offsetMs + (nowMonotonicMs - anchor.anchoredAtMonotonicMs)
```

- 起点: ShazamKit が返した `predictedCurrentMatchOffset`（無ければ `matchOffset`）を `currentOffsetMs` とし、照合成立時刻の単調時計（`systemUptime` ms）を `matchedAtMonotonicMs` とする（`anchorFromRecognition`）。
- 進め方: 以後は**単調時計の経過をそのまま加算するだけ**。ポーリングや再照合によるズレ補正は無い。補正の機会は「再認識（自動・手動）で同じ曲が当たったときの再錨」だけ（§1.3）。
- クロック整合: ネイティブ時刻（`systemUptime`）とアプリ側 `performance.now()` は原点が違いうるため、JS 側 `clockConverter.ts` が中央値オフセット（5 サンプル）で変換し、単調非減少を保証している。**Swift ネイティブ単体アプリでは変換は不要**（最初から `systemUptime` 系で統一する）。ただし Watch へ送る場合は時計ドメインを揃えること（§3）。
- ティック: 50ms 間隔（`SCHEDULER_INTERVAL_MS`）で `songPositionMs` を計算し直す。即時ティックも 1 回走らせる（開始・再錨の反映遅れ防止）。

現在行（`activeLyricIndex` + `scheduleLine`）:
- 現在行 = `startMs <= positionMs` を満たす最後の行のインデックス。最初の行より前は `−1`（＝idle 行）。
- 行が変わらなければ前回の `ScheduledLine` オブジェクトをそのまま返す（再入場しない）。
- 前方切替だけ拍合わせをする（巻き戻しは即時）: 拍信頼度 ≥ 0.5 かつ次の拍頭まで 0〜80ms なら拍頭まで待つ。80〜250ms なら行は即確定し `landsAtMs` に拍頭を記録（入場の予備動作だけが拍に着地する）。**歌詞時刻そのものは動かさない**。
- アウトロ（最終行 + 15 秒）または無音 4 秒の間はスケジューラが index −1 の空行を返し、舞台は idle に落ちる（音が戻れば時計位置から再開）。

### 2.5 歌詞キャッシュ（`lyricsCache.ts`）

- セッション内メモリのみ（ディスクに書かない、共有しない）。キー = ShazamKit の `trackId`、値 = LRCLIB レコード or null（「LRCLIB に無い」も答えとして保存）。
- 上限 64 件の LRU（get/set のたびに最新へ繰り上げ、最古から削除）。空文字 trackId はキーにしない。
- **取得失敗（network / 429 / malformed / abort）は保存しない** → 次の認識で再取得する。
- 効果: レコードの掛け直し等で同じ曲が再認識されても LRCLIB リクエストは 0 回（再錨のみ）。

### 2.6 取得失敗時・同期歌詞が無い時の表示（舞台の落とし方）

舞台ソース（`StageSource`、`useStageSource.ts` → `LyricStage`）の優先順位:

1. `synced`: timestamped 結果があり、スケジューラが有効な行を持つ → 行を追う。
2. `plain`: plain 結果で印字可能な段落がある → 歌詞シート（全文を静的に印字。行は追わない）。小注記「同期情報のない歌詞です」。
3. `unsynced`: plain（印字不可の空）/ instrumental / lyrics_unavailable → 名板（曲名・アーティスト）のみ + 理由の小注記（§1.4 の `unsyncedNote`）。音楽には拍・エネルギーで応じる。
4. `idle`: それ以外すべて（未認識、認識失敗、曲の終わり、無音 4 秒）。**idle 構成 = 壁時計**（HH:MM 大 + :SS + 日付行。無音でも時計は進む）+ 認識済み曲があれば caption（`アーティスト — 曲名`）を下部に残す。

個別の落とし方:
- LRCLIB 取得失敗: 結果は `lyrics_unavailable` として確定するので舞台は unsynced 名板 + 注記「歌詞が見つかりませんでした」、操作列には `lyrics_failed` 文言 + 再試行ボタン（§1.3）。**「同期していそうに見せる」ことはしない**のが設計書の決まり。
- 認識失敗（timeout 等）: 前の result を保持するので、前の曲の舞台がそのまま残り、message だけ出る。結果が無い状態で失敗すれば idle + message。
- 同期の確信が無い場面（アウトロ経過・無音 4 秒）は行を追わず idle へ落とす（上記）。

---

## 3. 耳モジュール契約（`modules/expo-musicage-ear/`）

モジュール名: `ExpoMusicageEar`。Swift 実装は `ios/ExpoMusicageEarModule.swift`（モジュール本体）+ `ios/EarAnalyzer.swift`（DSP）。
JS 契約の正本は `src/types.ts`。Swift との一致は `src/__tests__/nativeContract.test.ts` が文字列照合で担保している（関数名・イベント名・イベントのスカラー項目・禁止事項）。

### 3.1 関数（すべて controlQueue 直列実行）

| 関数 | シグネチャ | 備考 |
| --- | --- | --- |
| `now` | `now(): number`（同期） | `ProcessInfo.systemUptime * 1000`（ms、単調時計） |
| `startListening` | `startListening(): Promise<void>` | マイク許可要求 → AVAudioEngine 開始。許可拒否でも Promise は resolve し、エラーはイベントで返す。stop が割り込んだ世代の許可応答は無効化（generation 管理） |
| `stopListening` | `stopListening(): Promise<void>` | 照合もキャンセルし、エンジン停止、タップ除去、**オーディオセッションを必ず解放**（有効化後に失敗した経路でも） |
| `listenForMatch` | `listenForMatch(timeoutMs: number): Promise<void>` | §3.3。既に照合中なら無視。エンジン未実行なら `audio_setup_failed` イベント |
| `cancelMatch` | `cancelMatch(): Promise<void>` | タイマ取消 + SHSession 破棄 |

音声グラフ: `inputNode → analysisMixer（48kHz mono へ変換）→ mainMixerNode（outputVolume 0）→ outputNode`。
タップは analysisMixer（ミュートより前）に bufferSize 1024 で設置。セッションカテゴリは `.playAndRecord` / mode `.measurement` / options `[.mixWithOthers]`。
中断（`AVAudioSession.interruptionNotification`）: began で `interrupted` イベント。ended かつ `.shouldResume` ならセッション再有効化 + エンジン再開を試み、失敗したら `audio_setup_failed`。

### 3.2 イベント（名前は `NATIVE_EVENTS = ['onFeatures', 'onRecognition', 'onEarError']`）

`onFeatures` — 特徴量。周期は **20ms**（48kHz で hop 960 サンプル）:

```ts
interface NativeFeaturesEvent { t: number; rms: number; low: number; mid: number; high: number; }
// t はネイティブ単調時計 ms（バッファ末尾のホスト時刻由来）
// JS 側 EarFeatures は timestampMs に名前を変え、各値を 0..1 にクランプして渡す
```

DSP 仕様（`EarAnalyzer.swift`。Swift 移植ではこのファイルをほぼそのまま使える）:
- 窓 1024 サンプル Hann 窓 FFT（vDSP）。帯域: bin 幅 46.875Hz、low = bin 1–4（<200Hz）、mid = bin 5–42（200Hz–2kHz）、high = bin 43–511（>2kHz）。
- 値の写像: dBFS → floor −72 / ceiling −12 dB で 0..1 線形化 → 平方根（`src/audio/meterFeatureProcessor.ts` の `dbToEnergy` と同一仕様）。
- FFT セットアップ失敗時は `fatalError` せず failable init で nil を返し、モジュール側が `audio_setup_failed` に乗せる（nativeContract で担保）。

`onRecognition` — 照合成功:

```ts
interface NativeRecognitionEvent {
  trackId: string;          // SHMediaItem.shazamID
  title: string;            // 無ければ ""
  artist: string;           // 無ければ ""
  album?: string | null;    // SHMediaItem に album は無いので常に null
  artworkUrl?: string | null;
  matchedAtNativeMs: number; // 照合成立時の systemUptime ms
  currentOffsetMs: number;   // predictedCurrentMatchOffset 優先、無ければ matchOffset（秒→ms）
  durationMs?: number | null; // ShazamKit は長さを返さないので現行 Swift は送らない（型だけ用意）
}
```

JS 側マッピング（`mapNative.ts`）の検証: trackId が空、または `currentOffsetMs` が有限でない・負 → イベントを捨てて `invalid_match` エラーに変換。`durationMs` は有限かつ正のときだけ採用。

`onEarError` — `{ code: EarErrorCode }` のみ:

```ts
type EarErrorCode = 'microphone_denied' | 'audio_setup_failed' | 'interrupted'
                  | 'match_timeout' | 'match_failed' | 'invalid_match';
```

### 3.3 照合セッション（`listenForMatch` の中身）

- `SHSession` を新規作成し delegate を設定、タップからの PCM を `matchStreamingBuffer(_:at:)` に流す（照合中だけ。特徴量は常時）。
- タイムアウト: 引数 ms をそのまま `DispatchWorkItem` で controlQueue に予約。満了したら照合を終了して `match_timeout` を送る。現行の呼び出し値は常に 20,000ms。
- `didFind match`: 最初の mediaItem から上記ペイロードを組み立て、照合を終了してから `onRecognition` を 1 回だけ送る。検証 NG は `invalid_match`（§1.4）。
- `didNotFindMatchFor`: error ≠ nil のときだけ照合を終了して `match_failed`。error == nil は継続。
- セッション同一性は `ObjectIdentifier` で照合し、古いセッションのコールバックは捨てる。
- 状態はすべて controlQueue 上。タップスレッドは `MatchSink`（NSLock 保護）経由でセッションを参照するだけ。特徴量イベントは eventQueue 経由で送る。

---

## 4. Swift 移植時のファイル対応表

Expo ファイル → 役割（＝Swift 側で担うべき部品）。「写し方」は移植方針の目安。

| Expo ファイル | 役割 | Swift での写し方 |
| --- | --- | --- |
| `modules/expo-musicage-ear/ios/ExpoMusicageEarModule.swift` | 耳モジュール本体: 許可、AVAudioEngine グラフ、SHSession 照合、タイマ、中断処理、イベント送出 | **ほぼそのまま流用**（Expo の Module 定義部分を通常のクラスに置換）。契約（§3）は不変に保つ |
| `modules/expo-musicage-ear/ios/EarAnalyzer.swift` | 20ms 特徴量 DSP（vDSP FFT、帯域、dB 写像） | **そのまま流用** |
| `modules/expo-musicage-ear/src/types.ts` | 契約の型: EarFeatures / EarRecognition / EarErrorCode / イベント名・関数名 | Swift の struct / enum に写す。イベント名・コード文字列は一字一句同じにする |
| `modules/expo-musicage-ear/src/mapNative.ts` | イベント検証（invalid_match 変換）と 0..1 クランプ | Swift 側の受信検証として写す（ネイティブ単体なら送出前の検証に寄せてもよい） |
| `modules/expo-musicage-ear/src/clockConverter.ts` | ネイティブ↔JS 時計変換（中央値オフセット、単調保証） | 原則不要（時計を systemUptime に統一）。Watch 連携時のみ同等の変換が要る |
| `modules/expo-musicage-ear/src/__tests__/nativeContract.test.ts` | Swift ソースと契約の文字列照合テスト | Swift 側ユニットテストへ置換（関数名・イベント名・ペイロード項目の固定） |
| `src/recognition/useEarRecognition.ts` | 認識コントローラ: 状態遷移、試行管理、キャンセル、LRCLIB 連携、キャッシュ連携（§1） | 状態機械として写す（`MATCH_TIMEOUT_MS = 20_000` 含む） |
| `src/recognition/types.ts` | Track / LyricLine / LyricResult / RecognitionPhase / RecognitionViewState | struct / enum（associated value つき）に写す |
| `src/recognition/autoRecognition.ts` | 自動再認識トリガ（無音→有音エッジ、アウトロエッジ、armed 管理） | 純粋ロジック。そのまま写す（`SILENCE_REARM_MS = 4_000`） |
| `src/recognition/lrclibClient.ts` | LRCLIB クライアント: /api/get → /api/search、候補選定、名前正規化、エラー種別 | URLSession で写す。エンドポイント・ヘッダ・選定規則（§2.1）はそのまま |
| `src/recognition/lrc.ts` | LRC パーサ + `activeLyricIndex` | 純粋ロジック。そのまま写す |
| `src/recognition/resolveLyrics.ts` | レコード → LyricResult の振り分け（§2.2） | 純粋ロジック。そのまま写す |
| `src/recognition/lyricsCache.ts` | セッション内 LRU キャッシュ（64 件） | 純粋ロジック。そのまま写す |
| `src/recognition/recognitionCopy.ts` | 利用者向け文言の一覧 | 文言定数としてそのまま写す |
| `src/sync/lyricClock.ts` | 歌詞時計: LyricAnchor と再生位置推定 | 純粋ロジック。そのまま写す（中核） |
| `src/sync/lineScheduler.ts` | 現在行スケジューラ（拍合わせ 80/250ms、アウトロ判定 15 秒） | 純粋ロジック。そのまま写す。拍状態（BeatState）の型が別途要る |
| `src/app/useStageSource.ts` | 配線: 拍エンジン購読、無音 4 秒の idle 落ち、50ms ティック、舞台ソース選択（§2.6） | 移植対象のうち唯一「配線」層。舞台（LyricStage）移植と一体で写す。定数 `SCHEDULER_INTERVAL_MS = 50`、`BEAT_PUBLISH_MS = 60` |
| `src/app/MusicageApp.tsx` | 配線: 自動再認識の enabled 条件、ステータス表示 | enabled 条件（§1.5）とステータスラベルだけ写せば足りる |
| `src/audio/useNativeEar.ts` | 耳の状態機械（idle/requesting/listening/denied/error）、中断・バックグラウンド復帰、耳側エラー文言 | 聴取の開始/停止 UI を作るときに写す |
| `src/beat/beatEngine.ts` / `src/beat/types.ts` | 拍エンジンと無音判定（`SILENCE_RMS = 0.018`、ホールド 500ms） | 認識ループの入力（silence / nextBeatAtMs / confidence）の供給元。同期の拍合わせと自動再認識が依存するので一式写す |

関連テスト（仕様の裏取りとして移植先テストの元ネタになる）:
- `src/recognition/__tests__/useEarRecognition.test.tsx` — 遷移・再錨・キャッシュ・エラー文言の全ケース
- `src/recognition/__tests__/autoRecognition.test.ts` — トリガの発火条件
- `src/recognition/__tests__/lrclibClient.test.ts` / `lrc.test.ts` / `resolveLyrics.test.ts` / `lyricsCache.test.ts` / `types.test.ts` / `recognitionCopy.test.ts`
- `src/sync/__tests__/lyricClock.test.ts` / `lineScheduler.test.ts`
- `src/app/__tests__/useStageSource.test.tsx` / `MusicageApp.test.tsx` — 無音 4 秒の idle 落ち、自動再認識の配線

## 5. 移植時の注意（現行の既知事項）

- ネイティブイベントに試行 ID が無い。キャンセル直後の遅い `match_timeout` が次の試行に当たる可能性が phase2 進捗で指摘され、現行は「生きている試行 + 耳が listening」のガードで実用上防いでいる。Swift では最初から試行 ID をイベントに含めるのが安全（契約変更になるので §3 とセットで決める）。
- 同じ試行に認識イベントが 2 回来ると LRCLIB 検索が 2 回走りうる（phase2 進捗の指摘、現行コードも未対策）。Swift では試行終了を冪等にする。
- `phase = 'error'` は未使用（§1.1）。失敗表現は idle + message + retryable に寄っている。
- マイクを止めても歌詞時計は進む（仕様として許容済み）。止めるなら anchor の凍結が要るが現行に無い。
- ShazamKit は album と duration を返さない。よって現行の LRCLIB 検索は常に「名前正規化の完全一致」経路で動き、album_name パラメータも送られない（送る分岐はあるが album が常に null）。長さ経路は将来の recognizer 用に配線だけがある。
