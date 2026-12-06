# Expo版 MUSICAGE「拍エンジン」と「演出ルール（direction）」仕様メモ ― Swift移植用

調査対象: `~/workspace/projects/musicage`（Expo SDK 57 / RN / TS、読み取りのみ）
調査日: 2026-12-01
対象範囲: `src/beat/`、`src/direction/` の全ファイル、それらを使う側（`src/app/useStageSource.ts`、`src/sync/lineScheduler.ts`、`src/typesetting/{motion,useBeatSharedValues,GlyphLayer,LyricStage,layout,surgeColors,fonts}.ts`、`src/audio/`、`modules/expo-musicage-ear/`）と関連テスト。

**フェーズ3（Claude API による演出生成）は本メモの対象外。** Expo版のコードベースにも Claude API 連携の実装は存在しない（APIキーは将来 `expo-secure-store` に入れる方針が AGENTS.md にあるのみ）。本メモの direction はすべてルールベース（決定的）である。

前提となる時計の約束（移植時に最初に固定すること）:

- 拍エンジン・スケジューラ・舞台はすべて単調時計 `performance.now()` 相当（ms、double）の上に乗る。Swift では `CACurrentMediaTime()` 由来の単調 ms に統一する（ネイティブ耳モジュールはホスト時刻をこの時計へ変換してから JS へ渡している）。
- 毎フレーム React 再レンダーはしない設計。拍状態は「共有値（worklet が読む連続量）」と「最大 60ms 間引きの React 状態」に二重化されている。Swift では `CADisplayLink` / `TimelineView` 相当で毎フレーム読む観測値に寄せ、状態の publish は間引く形が対応する。

---

## 1. 拍エンジン（`src/beat/`）

ファイル: `types.ts`（型と公開定数）、`beatEngine.ts`（本体 `createBeatEngine`）、`energyProfile.ts`（サージ＝盛り上がり検出）。

### 1.1 入力：特徴量の形式と周期

入力は `EarFeatures`（`modules/expo-musicage-ear/src/types.ts` が正本、JS 側は `src/audio/types.ts` から再輸出）:

```ts
interface EarFeatures {
  timestampMs: number; // 単調時計 ms
  rms: number;         // 0..1
  low: number;         // 0..1 低帯域
  mid: number;         // 0..1 中帯域
  high: number;        // 0..1 高帯域
}
```

拍エンジンが実際に使うのは `timestampMs`、`rms`、`low` の3つだけ（mid/high は舞台の帯域メーター・エンベロープ用）。

生成側（ネイティブ、移植済みの Swift 版にも同等物があるはず）: `modules/expo-musicage-ear/ios/EarAnalyzer.swift`

- 48kHz mono Float32、ホップ 960 サンプル = **20ms ごとに1フレーム**、FFT 窓 1024 サンプル・Hann 窓・vDSP。
- 帯域分割（bin 幅 46.875Hz）: low = bin 1..4（<200Hz）、mid = bin 5..42（200Hz〜2kHz）、high = bin 43..511（>2kHz）。
- レベルの 0..1 化: dBFS に直し、floor −72dB / ceiling −12dB で線形化して平方根を取る。rms も同じ写像（ホップ 960 サンプルの時間領域 RMS から）。
- Expo Go 等のフォールバック経路（`src/audio/meterFeatureProcessor.ts`）も同じ dB 写像で `AudioFeatures` を作るが、拍エンジンへの入力形式は同一。

エンジンは入力周期を 20ms と仮定しない（後述のグリッド再サンプリングで吸収する）。テストでは 60ms 間隔や 20〜70ms ジッタでも 120BPM にロックすることが確認されている。

### 1.2 出力：`BeatState`

`push(features): BeatState` がフレームごとに返す。

| フィールド | 型 | 意味 |
|---|---|---|
| `bpm` | `number \| null` | 60000 / periodMs。グリッド未確立時は null |
| `confidence` | 0..1 | テンポ推定の信頼（後述）。無音中は減衰する |
| `phase` | 0..1 | 現在の拍内の位置。0 = 拍頭。内部表現は §1.5 |
| `pulse` | 0..1 | オンセットで 1 に跳ね、時定数 120ms で指数減衰する階段状パルス |
| `bar` | int | 小節番号（単調非減少、ジャンプしない） |
| `barConfidence` | 0..1 | 小節頭推定のマージン。推定なしは 0 |
| `nextBeatAtMs` | `number \| null` | 予測される次の拍頭（入力と同じ時計） |
| `energy` | 0..1 | rms の遅い追随値（時定数 400ms） |
| `silence` | bool | 無音判定（§1.5） |

オプション: `BeatEngineOptions { windowMs = 8000, minBpm = 60, maxBpm = 180 }`。

公開定数（`types.ts`）: `SILENCE_RMS = 0.018`、`DEFAULT_WINDOW_MS = 8000`、`DEFAULT_MIN_BPM = 60`、`DEFAULT_MAX_BPM = 180`。

### 1.3 前処理：20ms グリッドへの再サンプリング

内部グリッド `GRID_MS = 20`。

- 初回サンプルはそのまま1ステップ処理し、`nextGridMs = t + 20` とする。
- 2回目以降は、前サンプルと現サンプルの間で線形補間しながら `nextGridMs <= timestampMs` の間グリッドステップを進める（rms と low を補間）。
- `elapsed == 0` のサンプルは無視して現在状態を返す。
- `elapsed < 0`（時計の巻き戻り）または `elapsed > MAX_GAP_MS = 1000` の場合は `reset()` してから現サンプルを初回として処理する（長い空白を補間しない）。

### 1.4 オンセット（発音）検出

グリッドステップごと（`step(timeMs, rms, low)`）:

1. `lowAverage` = 直近 `LOW_AVERAGE_SAMPLES = 100/20 = 5` サンプル（100ms）の low の平均（履歴が空なら現在の low）。
2. `lowOnset = max(0, low − lowAverage)`。
3. オンセット強度 `strength = 0.7 * lowOnset + 0.3 * max(0, rms − previousRms)`。
4. 検出条件: オンセット履歴が `MIN_ONSET_HISTORY_SAMPLES = 500/20 = 25` サンプル（500ms）以上あり、かつ
   `strength > max(MIN_ONSET_STRENGTH = 0.02, mean + ONSET_SIGMAS(=2) * σ)`
   ここで mean/σ は直近 `ONSET_HISTORY_SAMPLES = 2000/20 = 100` サンプル（2秒）の strength の平均と標準偏差。
5. 不応期 `ONSET_REFRACTORY_MS = 100`ms：前回オンセットから 100ms 未満の検出は捨てる。
6. strength は毎ステップ履歴配列に push し、長さは `windowSamples = windowMs / 20 = 400`（8秒）で切り捨てる。

### 1.5 テンポ推定（拍周期）

更新タイミング: 履歴が 400 サンプル埋まり、かつ前回更新から `TEMPO_UPDATE_SAMPLES = 500/20 = 25` ステップ（500ms）経過したときだけ再推定する。

手順（`estimateTempo`）:

1. **平滑化**: オンセット履歴全体にカーネル `[1,2,3,2,1]/9`（±40ms）を畳み込む。周期がグリッドの整数倍でない拍が2つの半分のピークに割れるのを防ぐ。
2. **自己相関**: ラグ `lag`（単位=グリッドサンプル）について `sum(onsets[i] * onsets[i−lag]) / (N − lag)`。範囲は minBpm/maxBpm から `minLag = 60000/maxBpm/20`（=16.67→実効 ceil）、`maxLag = 60000/minBpm/20`（=50）。スコアは `firstLag−1 .. lastLag+1` まで計算する（放物線補間とピーク判定の端処理用）。
3. **ピーク収集**: `value > score(lag+1)` かつ（左端か `value >= score(lag−1)`）を満たす lag をピークとする（maxBpm のすぐ外側にあるピークの裾を拾うため左端は特別扱い）。
4. **オクターブ回避**: 全ピーク中の最大値 `bestPeak` に対し `score >= bestPeak * OCTAVE_TOLERANCE(=0.7)` を満たす**最も短い** lag を選ぶ（120BPM のクリックが 60BPM にロックしないため）。ピークが無ければ全体の最大 lag。
5. **放物線補間**: 選んだ lag の前後スコアから `offset = 0.5*(before−after) / (before − 2*peak + after)`（曲率が負のときのみ、±0.5 にクランプ）。`periodMs = clamp(chosen + offset, minLag, maxLag) * 20`。
6. **信頼度**: `confidence = clamp01((peak − mean) / (peak + 1e-6))`。mean は範囲内全ラグのスコア平均。ピークが突出しているほど 1 に近い。最良スコアが 0 以下なら推定なし（null）。

推定結果の適用:

- 初回ロック時: 位相を最後のオンセットからの経過で初期化する。`phase = ((now − lastOnsetMs) / periodMs) % 1`（オンセットが無ければ 0）。
- 周期が前回から `BAR_TEMPO_RESET_RATIO = 0.1`（10%）を超えて変わったら小節ヒストグラムをクリアする（§1.7）。

### 1.6 位相・パルス・エネルギー・無音の進め方

- **位相 `phase`**: 内部表現は `[-0.5, 1)`。グリッドステップごとに `phase += 20 / periodMs` し、`>= 1` で 1 を引いて拍カウント `beats` を +1（小節ヒストグラムも拍ごとに減衰、§1.7）。外部へ出すときは負なら +1 して [0,1) に直す。
- **オンセット時の位相引き寄せ**（`PHASE_PULL = 0.3`）: オンセットが来たら、
  - `phase < 0.5` なら `phase *= (1 − 0.3)`（拍頭へ寄せる）。
  - `phase >= 0.5` ならそのオンセットを次の拍とみなし `advanceBeat()` して `phase = (phase − 1) * (1 − 0.3)`（少し負になる＝拍頭直前として保持）。
  その後に小節頭の蓄積（§1.7）を行う。
- **`nextBeatAtMs`**: `lastGridMs − phase * periodMs + periodMs`。
- **`pulse`**: 毎ステップ `pulse *= PULSE_DECAY = exp(−20/120)`（時定数 120ms）。オンセットで `pulse = 1`。無音中は 0 に固定。
- **`energy`**: `energy += (rms − energy) * ENERGY_ALPHA`、`ENERGY_ALPHA = 1 − exp(−20/400)`（時定数 400ms の一次追随）。
- **無音**: `rms < SILENCE_RMS(0.018)` が `SILENCE_HOLD_MS = 500`ms 続いたら `silence = true`。無音中は pulse=0、拍位相と拍カウントは進み続けるが（グリッド維持）、`confidence *= SILENCE_CONFIDENCE_DECAY = exp(−20/1000)`（時定数 1秒）で減衰し続ける。オンセット処理・テンポ再推定は無音中は行わない（step の途中で return）。

### 1.7 小節頭（ダウンbeat）推定

4/4 前提（`BEATS_PER_BAR = 4`）。設計根拠は設計書 §3（2026-11-07）。

- **ヒストグラム**: 小節内スロット 0..3 ごとに「low オンセット強度」を蓄積する配列 `barHistogram[4]` と、減衰なしのオンセット回数 `barSlotOnsets[4]`、蓄積開始からの拍数 `barHistogramBeats` を持つ。
- **減衰**: 拍が進むごとに全スロットを `BAR_HISTOGRAM_DECAY = exp(−1/(8*4))` 倍（約8小節の記憶）。
- **蓄積**: オンセットが拍にロックしたとき（§1.6 の引き寄せ後）、その拍のスロット `beats % 4` に `lowOnset` を加算し、回数を +1。
- **マージン**: スロット s の優位度 `slotMargin(s) = (top − 次点) / top` を clamp01（top ≤ 0 なら 0）。
- **ロック条件**: `barHistogramBeats >= BAR_MIN_BEATS = 8`（2小節分）かつ最強スロットのオンセット回数 `>= BAR_MIN_SLOT_ONSETS = 2` かつ `margin >= BAR_LOCK_MARGIN = 0.4`。満たせばそのスロットを小節頭（`downbeatSlot`）として採用し、`barConfidence = margin`。
- **ヒステリシス**: 既にロック中の頭は、そのマージンが `BAR_UNLOCK_MARGIN = 0.2` 以上ある間は維持する（`barConfidence = margin`）。0.2 を割ったら再評価し、条件を満たさなければ頭なし（`barConfidence = 0`）に戻る。
- **小節番号の連続性**: `rawBar = floor((beats − (downbeatSlot ?? 0)) / 4)`。頭を付け替えるときは `barOrigin = 現在の bar − 新しい rawBar` と置き直すため、`bar` は決してジャンプも減少もしない（付け替え直後の1小節だけ長さが変わる）。
- **等強の拍では推定しない**: 4拍とも同じ強さのクリックではマージン ≈ 0 で `barConfidence` は常に 0、その場合も `bar` は4拍ごとに数え続ける。3/4 的なアクセント（全スロットを巡回）も同様にロックしない（テストで確認済み）。

### 1.8 拍エンジン定数一覧（値ごと）

| 定数 | 値 | 場所 |
|---|---|---|
| GRID_MS | 20 | beatEngine.ts |
| LOW_AVERAGE_SAMPLES | 5（=100/20） | 同 |
| TEMPO_UPDATE_SAMPLES | 25（=500/20） | 同 |
| ONSET_HISTORY_SAMPLES | 100（=2000/20） | 同 |
| MIN_ONSET_HISTORY_SAMPLES | 25（=500/20） | 同 |
| ONSET_SIGMAS | 2 | 同 |
| MIN_ONSET_STRENGTH | 0.02 | 同 |
| ONSET_REFRACTORY_MS | 100 | 同 |
| PHASE_PULL | 0.3 | 同 |
| PULSE_DECAY | exp(−20/120)（時定数120ms） | 同 |
| ENERGY_ALPHA | 1 − exp(−20/400)（時定数400ms） | 同 |
| SILENCE_HOLD_MS | 500 | 同 |
| MAX_GAP_MS | 1000 | 同 |
| SILENCE_CONFIDENCE_DECAY | exp(−20/1000)（時定数1秒） | 同 |
| OCTAVE_TOLERANCE | 0.7 | 同 |
| BEATS_PER_BAR | 4 | 同 |
| BAR_HISTOGRAM_DECAY | exp(−1/32) /拍 | 同 |
| BAR_LOCK_MARGIN | 0.4 | 同 |
| BAR_UNLOCK_MARGIN | 0.2 | 同 |
| BAR_MIN_BEATS | 8 | 同 |
| BAR_MIN_SLOT_ONSETS | 2 | 同 |
| BAR_TEMPO_RESET_RATIO | 0.1 | 同 |
| SMOOTHING_KERNEL | [1,2,3,2,1]/9 | 同 |
| SILENCE_RMS | 0.018 | types.ts |
| DEFAULT_WINDOW_MS / MIN_BPM / MAX_BPM | 8000 / 60 / 180 | types.ts |

### 1.9 サージ（盛り上がり）検出：`energyProfile.ts`

拍エンジンとは別の純粋ロジック＋小さなトラッカー `createEnergyProfile()`。設計書 §4。曲内での相対的な盛り上がりを検出し、舞台のパレット変化とグローの上限を駆動する（§3.5）。

入力 `EnergySample`（耳フレームごとに、拍状態と一緒に供給）: `{ timestampMs, energy（拍エンジンの energy）, low, confidence, silence, periodMs | null }`。出力 `Surge { active, strength 0..1 }`。

アルゴリズム:

1. レベル `levelOf(energy, low) = clamp01((clamp01(energy) + clamp01(low)) / 2)`。
2. フレームを `PROFILE_HOP_MS = 100`ms に間引く（ホップごとに1サンプル）。
3. 移動平均窓 `profileWindowMs(periodMs) = clamp(8小節 × 4拍 × periodMs, 8000, 32000)`。periodMs が null/0 なら代替 `PROFILE_DEFAULT_PERIOD_MS = 500`（120BPM）。120BPM では 16秒。
4. 累積分布: 移動平均の列をヒストグラム（`PROFILE_BINS = 64` ビン、0..1）に入れる。ただし**判定中の区間自身は分布に入れない**: 平均値はまず pending キューに入り、窓1つ分（windowSamples）古くなってからヒストグラムへ移す。
5. 分位点: `percentile(hist, total, q)` = 累積カウントが q に達するビンの上端。サージ下限 = 0.70 分位（上位30%、`SURGE_TOP_FRACTION = 0.3`）、上限 = 0.95 分位。
6. 強度 `surgeStrength = clamp01((current − p70) / max(p95 − p70, SURGE_MIN_SPREAD = 0.08))`。
7. **ガード**（`surgeAllowed`、すべて満たすときだけ強度を有効化）:
   - `confidence >= SURGE_MIN_CONFIDENCE = 0.5`
   - 無音終了から `SURGE_SILENCE_HOLDOFF_MS = 8000`ms 以上
   - 分布の履歴 `>= SURGE_MIN_HISTORY_MS = 16000`ms 分
8. 無音フレームは分布に入れず、その間は `NO_SURGE` を返す（針を上げた時間が後段を相対的に大きく見せないため）。
9. 時刻の巻き戻り・1000ms 超のギャップで全状態クリア（`reset()` と同じ）。曲が変わったら呼び出し側が `reset()` する。

舞台側の平滑化（`smoothSurge`、§3.1 で使用）: 一次追随、attack 時定数 `SURGE_ATTACK_MS = 600`ms / release `SURGE_RELEASE_MS = 1500`ms。


---

## 2. 演出ルール（direction、`src/direction/`）

ファイル: `types.ts`（型）、`ruleBasedDirector.ts`（本体 `directSongByRules`）、`palettes.ts`（色ファミリー）、`hash.ts`（FNV-1a）、`surge.ts`（サージ時の色の行き先）、`validateDirection.ts`（外部由来 direction の検証）。

### 2.1 入出力の型

入力: `directSongByRules(lines: string[], seed: string): SongDirection`

- `lines` は曲の歌詞行テキスト（同期歌詞の行列、trim 前の生文字列）。空行はセクション区切りとして意味を持つ。
- `seed` は呼び出し側（`useStageSource`）が `"${artist}/${title}"` を渡す。歌詞が無い曲では lines = [] で seed だけが効く。
- **入力は歌詞テキストと seed のみ。** 音量・拍・部屋の状態は一切読まない（「音量でサイズを決めない」が製品ルール）。エネルギー連動は direction の外（サージ、§1.9/§3.5）でのみ起きる。

出力:

```ts
interface SongDirection {
  palette: Palette;        // { background, ink, accent, accentHigh?, light? } いずれも #RRGGBB
  texture: Texture;        // 'paper' | 'grain' | 'void' | 'scan'
  tempoFeel: TempoFeel;    // 'still' | 'sway' | 'march' | 'drive'（ルール版は常に 'sway'）
  idleGlyphs: string;      // ルール版は常に DEFAULT_IDLE_GLYPHS = '0123456789○△□＝ー'
  lines: LineDirection[];  // 入力行と同数・同順
}

interface LineDirection {
  font: FontKey;           // 'mincho'|'mincho-old'|'gothic'|'gothic-heavy'|'gothic-round'|'brush'
  weight: FontWeight;      // 'light'|'regular'|'bold'
  size: Size;              // 'xs'|'s'|'m'|'l'|'xl'
  orientation: 'vertical' | 'horizontal';
  entrance: Entrance;      // 'cut'|'drop'|'rise'|'scatter'|'trace'|'fade'|'print'|'gather'|'slide'
  hold: Hold;              // 'still'|'pulse'|'drift'|'shake'|'breathe'
  emphasis: number[];      // 強調する文字インデックス（コードポイント単位、最大3）
  accent: boolean;         // サビ相当行か
  ornament: Ornament;      // 'none'|'rule'|'frame'|'grid'|'circle'|'numeral'
  placement?: Placement;   // 'center'|'top-left'|'top-right'|'bottom-left'|'bottom-right'（省略可）
}
```

書体の実体（`src/typesetting/fonts.ts`、同梱フォント）: mincho = Shippori Mincho、mincho-old = Zen Old Mincho、gothic = Zen Kaku Gothic New（Regular/Bold の2ファイル）、gothic-heavy = Dela Gothic One、gothic-round = Zen Maru Gothic、brush = Yuji Syuku。`weight: 'bold'` で別ファイルがあるのは gothic のみで、他書体は regular にフォールバックする。

`DEFAULT_PALETTE = { background '#0B0B0C', ink '#F2EFE6', accent '#D7263D', accentHigh '#FF4D5E' }`（direction が無い場面の既定）。

### 2.2 ランダム要素の扱い：乱数は無く、すべて決定的

- `Math.random` は使わない。同じ lines と seed では常に同じ SongDirection を返す（テストで保証）。
- 擬似的な「散らし」は **FNV-1a 32bit ハッシュ**（`hash.ts`）によるプールの回転で作る:
  - 初期値 `0x811c9dc5`、文字コード（UTF-16 code unit）ごとに `h ^= code; h = (h * 0x01000193) mod 2^32`。
  - `rotated(pool, key)` = pool を `fnv1a(key) % pool.length` だけ回転させた列。候補列の先頭から条件を満たすものを選ぶ。
  - キーの形式: 入り・滞留・配置は `"${seed}:${行番号}:entrance"` のように seed と行位置を含む。パレットの種引きと signature ornament は行テキストそのもののハッシュを使う（同じテキストは常に同じ結果）。
- Swift 移植では UTF-16 code unit 単位の FNV-1a をそのまま再現すること（Swift の `String` は grapheme 単位なので、`Array(text.utf16)` で回す）。

### 2.3 行ごとの決定規則（`ruleBasedDirector.ts`、全列挙）

事前集計（`shapesOf`）: trim した非空行について出現回数を数える。

- `repeated`: 同一テキストが `MIN_ACCENT_REPEATS = 2` 回以上出現。
- `returning`: repeated かつ 2回目以降の出現。
- `chorusHead`: repeated かつ直前の非空行が repeated でない（繰り返し行の連続の先頭＝構造的な山）。空行は「直前 repeated」をリセットする。
- 文字数 `length` はコードポイント数（`[...text]`）。

#### (a) 書体 font / weight

- 漢字率（`\p{Script=Han}` の文字の割合）`>= KANJI_MINCHO_RATIO = 0.4` → `mincho`。
  - 注: 仕様の文面は 0.5 だが、実例（10文字中漢字4）を通すため実装は 0.4。
- それ以外で、感嘆符（`！` または `!`）を含む、または repeated → `gothic-heavy`。
- それ以外 → `gothic`。
- **1曲2書体まで**（`MAX_FONTS = 2`）: 3つ目の書体が必要になったら gothic（既に使っていればそれ、無ければ使用済みの最初の書体）へ寄せる（`limitFonts`）。
- weight: font が `gothic-heavy`、または returning かつ font が `gothic` のとき `bold`、それ以外 `regular`。

#### (b) サイズ size

基本サイズ `baseSize(length)`: `<=12 → l`、`<=20 → m`、`<=30 → s`、`>30 → xs`。

優先順:

1. **xl 予算**（後述）に選ばれた行 → `xl`。
2. returning 行 → baseSize を1段上げる（上限は `l` まで、xl にはならない）。
3. 通常行 → baseSize。ただし repeated でなく直前の表示行と同サイズならコントラスト付け（`contrast`）: 1段上（xl 除外、かつ上がり先ごとの長さ上限 `CONTRAST_UP_LIMIT = { s: 32, m: 22, l: 14 }` 以内のとき）へ上げるか、それが無理なら1段下げる（下限 `s`）。

xl 予算（`xlLines`、最大 `MAX_XL_LINES = 3` 行）: まず returning かつ `length <= XL_PEAK_LENGTH = 8` の行を、chorusHead のものを先に、同順序なら行順で。残り枠は非 returning かつ `length <= XL_SHORT_LENGTH = 4` の短い行を行順で埋める。

#### (c) 組み方向 orientation

- 英数字率（`[A-Za-z0-9]`）`>= 0.5`、または `length > LONG_LENGTH = 20` → `horizontal`。
- それ以外は `vertical`。ただし直前2表示行が両方 vertical で、この行が `length <= FLIP_LENGTH = 14` なら `horizontal` に倒す（縦3連続を避ける）。

#### (d) 入り entrance

候補列を次の順で連結し、「直前 `ENTRANCE_MEMORY = 2` 表示行の入りと重ならない」「長文（length > 20）では scatter/gather でない」を満たす最初のものを選ぶ（どれも駄目なら `fade`）:

1. returning 行のみ: `rotated(PEAK_ENTRANCES = ['drop','gather','print'], "${text}:peak")`（決めの入り）。
2. 行の性格による優先列 `characterEntrances` を `rotated(..., "${seed}:${i}:prefer")`:
   - 感嘆符あり → `['drop','cut','slide']`
   - 長文（>20）→ `['slide','print','fade']`
   - 英数字率 >= 0.5 → `['slide','cut','rise']`
   - 漢字率 >= 0.4 → `['print','trace','fade']`
   - それ以外 → `[]`
3. 全語彙 `rotated(ENTRANCE_POOL = ['cut','drop','rise','scatter','trace','fade','print','gather','slide'], "${seed}:${i}:entrance")`。

#### (e) 滞留 hold

- returning 行 → 常に `pulse`。
- それ以外 → `rotated(HOLD_POOL = ['still','pulse','drift','shake','breathe'], "${seed}:${i}:hold")` のうち直前行の hold と異なる最初のもの（無ければ `still`）。

#### (f) 配置 placement

- returning 行 → 常に `center`。
- それ以外 → `rotated(PLACEMENT_POOL = ['top-right','bottom-left','center','top-left','bottom-right'], "${seed}:${i}:placement")` のうち直前行と異なる最初のもの（無ければ `center`）。

#### (g) 強調 emphasis

- returning 行: `peakEmphasis` = 漢字があれば「最初の漢字・中間の漢字・最後の漢字」のインデックス（重複除去・ソート済み）。漢字が無ければ空白以外の最初と最後の文字。
- 通常行: 最初の漢字のインデックス1つ（漢字が無ければ空）。

#### (h) アクセント accent / 装飾 ornament

- `accent = repeated`（2回以上歌われる行は毎回サビ相当。§3.1 のサージ連携にも使う）。
- ornament: returning 行 → `SIGNATURE_ORNAMENTS = ['frame','circle']` の `fnv1a(text) % 2`（同じテキストは常に同じ印）。それ以外は size が xl なら `rule`、他は `none`。

#### (i) 空行

trim して空の行は固定値: font は `limitFonts('gothic')`（2書体制約の消費に数える）、weight regular、size xs、orientation vertical、entrance fade、hold still、emphasis []、accent false、ornament none、placement なし。

### 2.4 曲レベルの決定：パレット・質感（`palettes.ts`）

8つの手調整ファミリーから1つを選ぶ。辞書は部分文字列マッチで、各行につき「行内に含まれる相異なる辞書語の数」を数える（同じ語の行内重複は1回）。

| key | 名前 | texture | 辞書語 | background | light | ink | accent | accentHigh |
|---|---|---|---|---|---|---|---|---|
| sumi | 墨と朱 | paper | （なし） | #0E0D0C | #F0E6D2 | #F2EFE6 | #D7263D | #FF4D5E |
| ai | 藍と月 | void | 夜 月 星 闇 眠 夢 影 窓 静 | #0A0C14 | #C9D6F2 | #E8ECF4 | #7FA6FF | #A9C4FF |
| sabi | 鉄錆 | scan | 街 鉄 錆 機械 駅 煙 線路 工場 ビル 車 | #100D0B | #E3B38A | #EFE4D6 | #E0783C | #FF9A55 |
| umi | 深海 | grain | 海 雨 水 波 涙 青 川 潮 泳 | #080F10 | #A8E0DA | #E4F1EE | #3FC8B4 | #6FE6D4 |
| kohaku | 琥珀 | paper | 光 朝 夜明け 太陽 金 炎 火 燃 暁 | #110E08 | #F2CC7A | #F5EEDC | #F0B429 | #FFD15C |
| hana | 緋と花 | grain | 花 桜 春 恋 唇 甘 薔薇 色 | #120A0E | #F0B8C8 | #F6E9EE | #F06292 | #FF8FB5 |
| koori | 氷 | void | 雪 白 冬 氷 透 凍 息 銀 | #0B0D0F | #DCE6EE | #F4F7FA | #6EC6E8 | #9ADCF4 |
| midori | 翠 | paper | 森 木 草 風 緑 土 山 葉 野 | #0A0F0B | #BFDDB0 | #ECF2E6 | #7CC46A | #A3E08E |

選択規則（`paletteFamilyFor(lines, seed)`）:

- ヒット数最多のファミリーが勝つ。同点なら「最初のヒットがより早い行にある」方、それも同じなら表の順序（sumi→midori）。
- ヒットが全ファミリー 0 の場合（sumi の辞書は空なので sumi はヒットで選ばれることはない）: `PALETTE_FAMILIES[fnv1a(seed) % 8]` で種引きする（sumi を含む8つ全部が候補）。
- 採用ファミリーの `palette`（コピー）と `texture` が SongDirection の palette/texture になる。行方向の決定には影響しない。
- コントラスト保証（テスト）: 全ファミリーで ink 対 background が 10:1 以上、accent が 3.5:1 以上。

補助関数（舞台側でも使う）:

- `mixHex(a, b, t)`: #RRGGBB を sRGB で線形混合。
- `lightHexFor(palette)`: `palette.light` があればそれ、無ければ `mixHex(ink, accent, 0.4)`（LIGHT_ACCENT_MIX = 0.4）。
- `contrastRatio(a, b)`: WCAG 2 相対輝度によるコントラスト比。
- `paletteFamilyKeyFor(palette)`: 色値の一致からファミリー key を逆引き（設定画面の表示用）。

曲レベルの残り: `tempoFeel` は常に `'sway'`、`idleGlyphs` は常に `DEFAULT_IDLE_GLYPHS`。

### 2.5 サージ時の色の連続変化（`surge.ts` + `typesetting/surgeColors.ts`）

direction の静的な色に対し、サージ強度 s（0..1、§1.9）で毎フレーム連続に寄せる:

- accent: `accent → accentHigh`（無ければ accent 自身）へ s の割合で混合（`surgeHighHex`）。
- ink: 同じ行き先へ最大 `INK_TINT_MAX = 0.15` だけ混合（`surgeInk`、s=1 でも 15%）。
- background は混ぜない（黒の基調と平均輝度を保つ）。

### 2.6 検証（`validateDirection.ts`）

フィクスチャや将来の外部生成 direction を受ける際の検証。1つでも壊れたら全体を null にする。Swift では「外部から読んだ direction のサニタイズ」として同等品が要る。

- palette の background/ink/accent は `#RRGGBB` 必須、accentHigh/light は任意だが形式必須。
- texture / tempoFeel / 各行の font / weight / size / orientation / entrance / hold / ornament / placement は閉じた列挙のいずれか。
- 行数は歌詞行数と一致。emphasis は最大3個、各インデックスはその行の文字数未満の整数。
- 1曲の書体は2種まで、xl は3行まで。
- 隣接行で `scatter` の連続、`shake` の連続を禁止。

ルール版 director の出力は常時この検証を通る（テストで保証）。

---

## 3. 舞台への適用方法（入り・滞留・退場と拍の連動）

### 3.1 配線（`src/app/useStageSource.ts`）

- 耳ストリームの全フレームを1つの拍エンジンへ `push` し、結果を:
  - 毎フレーム共有値へ書き込む（`useBeatSharedValues.write`、再レンダーなし）。
  - React 状態へは「新しい pulse の立ち上がり（オンセット）時即時」または `BEAT_PUBLISH_MS = 60`ms 間引きで publish する。
- エンジン状態 → 共有値: pulse、phase、bar、confidence、energy、`nextBeatAtMs`（null は 0）、`periodMs`（bpm から逆算、null は 0）。pulse の立ち上がりを検出したら `lastOnsetAtMs` にそのフレームの timestampMs を記録する（舞台時計上の「最後にロックしたオンセット」）。
- 帯域エンベロープ（low/mid/high の舞台表示用）は attack 20ms / release 150ms の一次追随で別途平滑化する。
- サージ: `energyProfile.push({energy, low, confidence, silence, periodMs})` の音響強度と「現在表示中の行が accent 行なら 1」の OR（max）を取り、`smoothSurge`（attack 600ms / release 1500ms）で平滑化して共有値 `surge` に書く。新曲（新しい trackId）では profile を reset する。
- 無音の扱い: エンジンのグリッドは無音中も小節を数え続けるが、舞台側は最後に音があったときの `bar` で凍結する。`status !== 'listening'` ではエンジンと profile を reset し、静かな BeatState（`QUIET_BEAT`）を流す。
- スケジューラは 50ms 間隔（`SCHEDULER_INTERVAL_MS`）で回し、歌詞時計の位置から現在の行を求める。

### 3.2 行の切り替えと拍頭アンカー（`src/sync/lineScheduler.ts`）

歌詞のタイミング自体は動かさない。前進切り替えのときだけ、入りの「着地」を拍頭に合わせる:

- 定数: `ALIGN_WINDOW_MS = 80`、`LANDING_WINDOW_MS = 250`、`OUTRO_MS = 15000`、最低信頼 `MIN_BEAT_CONFIDENCE = 0.5`。
- 前進切り替え（index が増える）かつ `beat.confidence >= 0.5` かつ `nextBeatAtMs` がある場合:
  - 次の拍頭まで 0〜80ms なら、切り替えを**見送る**（拍頭が来た次の tick で切り替わる＝実質、拍頭に着地）。
  - 80ms 超〜250ms なら即時確定し、`landsAtMs = nextBeatAtMs` を注記する。入りはこの拍頭に着地するよう前倒しで準備する（§3.3 anticipation）。
  - 250ms 超、または信頼度不足なら通常どおり即時開始（landsAtMs なし）。
- 巻き戻し（index が減る）は常に即時。
- 最終行から `OUTRO_MS = 15秒` 過ぎたら idle（index −1）に戻る。部屋が `SILENCE_REARM_MS = 4000`ms（`src/recognition/autoRecognition.ts`）以上静かでも idle に落とす。

### 3.3 モーション（`src/typesetting/motion.ts`）

字形ごとの変換 `glyphTransform(input): { dx, dy, scale, opacity, rotateDeg }` は純関数（worklet）。入力は direction の entrance/hold、経過時間、字形位置、拍の共有値（lastOnsetAtMs / nextBeatAtMs / periodMs / low / bar / confidence）、`feel`（tempoFeel の振幅係数）、seed（行番号+1）、reducedMotion、無音フラグ、anticipationMs、exiting フラグ。

**拍の連続量化**（エンジンの階段状の値を毎フレームの連続値へ）:

- `derivePulse(now, lastOnsetAtMs) = exp(−(now − lastOnsetAtMs)/120)`（オンセット前・無しは 0。古い予測でパルスを捏造しない）。
- `derivePhase(now, nextBeatAtMs, periodMs)`: 次拍頭までの残りを周期で割り、小数部から現在位相を求める。予測が1拍古くても剰余で正しく読める。グリッドなしは 0。
- anticipation（拍の予備動作）: 位相が `ANTICIPATION_START = 0.85` を過ぎたら半正弦で 0→1→0。深さ `ANTICIPATION_DEPTH = 0.02`（scale の引き込み量）。

**入りの所要時間**（`ENTRANCE_DURATION_MS`、字形単位。行全体は「最終字形の stagger + duration」）:

| entrance | duration | stagger / 備考 |
|---|---|---|
| cut | 0 | 即時 |
| drop | 420 | バネ（下記）。開始位置 dy = −40px |
| rise | 420 | バネ。開始位置 dy = +24px |
| scatter | 600 | 字形ごとに seed ハッシュで ±30px・回転 ±12° からバネで収束。遅延は拍グリッド連動（下記） |
| trace | 500（実効は ramp 120ms/字） | 字形ごとに 60ms ずつ遅れて opacity ランプ |
| fade | 300 | opacity のみ |
| print | 160/字 | 70ms ずつ（行全体の広がり上限 900ms）、scale 1.12 から easeOut で着地 |
| gather | 700 | 全字形同時、各自方向へ 90px からバネで収束（回転なし） |
| slide | 360 | 30ms ずつ（広がり上限 600ms）、左 −56px から easeOut |

- バネ: `spring(t) = 1 − exp(−6t)·cos(9t)`（t>=1 でちょうど 1、恒等に着地）。drop/rise/scatter/gather が使う。
- **scatter の拍連動 stagger**: periodMs がある場合、遅延は拍の 16 分音符（periodMs/4）単位に量子化し、行全体を1拍（9字以上は2拍）に広げる。グリッドが無ければ固定 40ms/字。
- **拍頭アンカー時の入り**（drop/rise のみ、anticipationMs > 0 の場合）: 入りの時計は着地（拍頭）から測り、着地前は elapsed が負になる。バネを再パラメータ化し、`spring(u)` が最初に 1 に達する点 `LANDING_SPRING_U = π/18` がちょうど着地に来るようにする。着地前は潜り込みながら scale が最大 `LANDING_CROUCH = 0.08` 沈む（予備動作）。GlyphLayer 側では anchor = landsAtMs（無ければ行開始）、`anticipationMs = landsAtMs − startedAtMs` として渡す。

**滞留 hold**（入りが終わってから効く。reducedMotion 時と `still` は恒等＝SETTLED）:

- 共通の減衰: `confidence < 0.5` の間は拍駆動の振幅をすべて **1/4** にする（推測で同期して見せない）。無音中は drift 以外の拍駆動 hold を止める。
- `pulse`: 字形ごとに拍の割合ずつ遅れた波（行全体を1拍で横断）で scale を振る。振幅 `(0.06 + 0.06*low) * feel * (強調字は1.6倍)`、これに anticipation の引き込み `−0.02 * anticipation(phase)` を加える。
- `shake`: pulse > 0.5 の間だけ、拍位相の 1/16 刻みのステップで seed ハッシュから ±1.5px の dx/dy（グリッドなしは 60ms 刻みにフォールバック）。
- `breathe`: 2小節周期（`bar % 2` と位相から作る cycle）で scale を `±(0.02 + 0.02*low)` 振る正弦。
- `drift`: 拍に連動しない。字形ごとに位相のずれた正弦で dx/dy を振る（振幅 `2 + 4*low` px、周期 1300ms / 1700ms）。無音でも止まらない。

**tempoFeel の振幅係数**（`TEMPO_FEEL_FACTOR`、pulse の振幅にだけ掛かる）: still 0.5 / sway 1.0 / march 1.3 / drive 1.6。ルール版は常に sway なので実効 1.0。

**退場 exit**（direction に退場の語彙は無く、入りから決定的に導く）:

| 入り | 退場 | 動き |
|---|---|---|
| drop | fall | dy +60px（p²）で落下、フェード |
| rise | rise | dy −48px で上昇、フェード |
| scatter / gather | scatter | ハッシュ方向へ ±44px・回転 ±14° で拡散 |
| trace / print | trace | 末尾の字から 45ms 刻み・110ms ランプで消去 |
| fade | fade | 300ms フェード |
| cut | cut | 0ms（即消え） |
| slide | slide | 右へ +48px（p²）で抜ける |

- 自然な所要: fall/rise/slide 320ms、scatter 420ms、fade 300ms、trace は `110 + 45*(字数−1)`ms。
- **1拍キャップ**: グリッドがある場合、退場は `min(自然長, periodMs)` に切り詰める（次の行の場所へ残らない）。行が切り替わった瞬間から前行の退場が始まる（LyricStage が前シーンを保持して再生）。
- 退場の時計が未来にアンカーされている間（elapsed < 0）は恒等のまま保持する。

**認識ドロップ**（曲が確定した瞬間の一度だけの演出、設計書 §7）: `dropHeadMs` で発火時刻以降の最初の拍頭に着地させる。条件: グリッドあり、`confidence >= 0.5`、拍頭までの待ちが `DROP_MAX_WAIT_MS = 1000`ms 以内。外れたら即時。アイドル字形は scatter で退場し、最初の行は entrance を `drop` に差し替えてその拍頭に着地する（全体で仕様の2秒以内）。

### 3.4 サイズ・レイアウトへの適用（`src/typesetting/layout.ts`、要点のみ）

- 字サイズ: `SIZE_RATIO = { xs: 0.045, s: 0.06, m: 0.08, l: 0.11, xl: 0.16 }` × 画面幅(px)。強調字は1段上のサイズ。
- 縦組み: 字形は正方形セルで下へ積み、列は 1.4×sizePx ずつ左へ。2列（横組みは2行）を超える場合は1段ずつサイズを下げて再試行（xs まで）。
- placement がある場合、組版後のブロック全体を印刷領域の中央/四隅へ寄せる。placement 無しは古典配置（縦=中央列・上寄せ、横=左寄せ・上下中央）。

### 3.5 グローと質感への適用

- 拍頭グロー（`surgeColors.ts`）: 強調字（最大 `GLOW_MAX_GLYPHS = 3` 字）のみに、サージ中だけ。量 = `pulse（連続版） × surge × (confidence < 0.5 なら 0.25)`。半径最大 `GLOW_RADIUS_MAX_PX = 8`px、不透明度最大 `GLOW_OPACITY_MAX = 0.9`。
- 質感 texture（paper/grain/void/scan）は背景レイヤー（`src/textures/`）が SongDirection.texture で切り替える。パレットの `light`（ランプ色）は背景の光だまりの色。無音中はランプが消える（共有値 silence で制御）。

---

## 4. Swift 移植：ファイル対応表

「そのまま写すべき」= ロジックと定数を 1:1 で移植するもの。Expo 側の正本ファイルと、Swift 版での想定配置（既存の `App/MusicageSpike/` 構成に合わせた提案）。

| Expo（正本） | 役割 | Swift 移植先（提案） | 移植方針 |
|---|---|---|---|
| `src/beat/types.ts` | BeatState / オプション / 公開定数 | `Beat/BeatTypes.swift` | そのまま写す |
| `src/beat/beatEngine.ts` | 拍エンジン本体 | `Beat/BeatEngine.swift` | そのまま写す（純ロジック、UI 依存なし） |
| `src/beat/energyProfile.ts` | サージ検出 | `Beat/EnergyProfile.swift` | そのまま写す（純関数群＋小さな struct） |
| `src/utils/clamp.ts` | clamp01 | （各所の小ユーティリティへ） | そのまま |
| `src/direction/types.ts` | Direction の型と列挙 | `Direction/DirectionTypes.swift` | そのまま写す（enum 化） |
| `src/direction/hash.ts` | FNV-1a | `Direction/FNV1a.swift` | そのまま写す。**UTF-16 code unit 単位**で回すこと |
| `src/direction/ruleBasedDirector.ts` | ルールベース演出 | `Direction/RuleBasedDirector.swift` | そのまま写す（決定的。正規表現の Han 判定は `CharacterSet` / unicode scalar の script 判定で代替し、テストで照合） |
| `src/direction/palettes.ts` | 色ファミリー8種と選択・色演算 | `Direction/Palettes.swift` | そのまま写す（色値は本メモ §2.4 の表が正） |
| `src/direction/surge.ts` | サージ時の色の行き先 | `Direction/SurgePalette.swift` | そのまま写す |
| `src/direction/validateDirection.ts` | 外部 direction の検証 | `Direction/ValidateDirection.swift` | そのまま写す（将来の外部入力用。今は fixture 読み込みで使用） |
| `src/sync/lineScheduler.ts` | 行スケジューラ＋拍頭アンカー | `Sync/LineScheduler.swift` | そのまま写す |
| `src/typesetting/motion.ts` | 入り・滞留・退場の変換 | `Stage/GlyphMotion.swift` | そのまま写す（毎フレーム評価の純関数として） |
| `src/typesetting/useBeatSharedValues.ts` | 拍状態の二重化と帯域エンベロープ | `Stage/BeatSharedValues.swift`（観測値の保持） | 構造を写す（Reanimated 固有部分は SwiftUI の描画時計へ読み替え） |
| `src/typesetting/surgeColors.ts` | サージ色・グロー量 | `Stage/SurgeColors.swift` | そのまま写す |
| `src/typesetting/layout.ts` | サイズ比・組版・placement | 既存の字形レイアウト側 | SIZE_RATIO と placement・段下げ規則を写す |
| `src/typesetting/fonts.ts` | FontKey と実フォントの対応 | 既存のフォント取得側 | 対応表を写す（TTF は Expo 版と同一ファイルを使う運用が既に確立） |
| `src/app/useStageSource.ts` | 全体の配線（エンジン駆動・サージ合成・スケジューラ駆動・ドロップ発火） | `App/StageSource.swift` 相当 | ロジックを写す（React フック固有の再レンダー間引きは、60ms publish と pulse 立ち上がり即時 publish の規則として再現） |
| `modules/expo-musicage-ear/src/types.ts` + `ios/EarAnalyzer.swift` | EarFeatures 契約と特徴量生成 | 既存の Swift 耳モジュール | 契約（20ms ホップ・帯域・dB 写像）は既に Swift が正本側。timestampMs の時計系だけ要一致確認 |

移植しなくてよいもの: React/Reanimated 固有の配線（GlyphLayer・LyricStage のコンポーネント構造そのもの）、`src/visualizer/`（模様選択は direction の外）、`src/textures/` のシェーダ実装（texture の「値」の受け渡しだけ合わせる）。

### 4.1 移植の検証に使えるテスト（Expo 側、期待値の正本）

| テスト | 検証内容 |
|---|---|
| `src/beat/__tests__/beatEngine.test.ts` | 90/120/150BPM で ±3BPM・信頼 >0.5、60ms 間隔・ジッタ耐性、phase/pulse の形、無音の減衰、ギャップ/巻き戻しでリセット、小節頭（アクセント位置0..3、等強では推定なし、3/4 ではロックしない、無音で頭が保持される） |
| `src/beat/__tests__/syntheticClicks.ts` | 合成クリック生成器（ピーク 0.9、床 0.05、減衰 80ms。アクセント版は弱拍 0.4）。Swift テストでも同じ波形を作れば数値を直接比べられる |
| `src/beat/__tests__/energyProfile.test.ts` | 窓・分位・強度・ガードの純関数と、バース→コーラスの遷移、無音ホールドオフ、履歴不足での不発 |
| `src/direction/__tests__/ruleBasedDirector.test.ts` | 決定性、2書体/3xl 制約、書体・サイズ・方向の規則、入りが3行窓で重複しない、長文は scatter/gather なし、returning 行の昇格（サイズ・印・pulse・center・強調・決め入り）、パレット選択 |
| `src/direction/__tests__/palettes.test.ts` | 8ファミリーの順序・辞書語数・コントラスト下限、mixHex/lightHexFor/percentile 相当、タイブレーク規則、種引き |
| `src/direction/__tests__/validateDirection.test.ts` | 検証の受理/拒否ケース全般 |
| `src/typesetting/__tests__/motion.test.ts` | 入り・退場・滞留の数値（存在する。移植時は期待値の照合に使う） |
| `src/sync/__tests__/lineScheduler.test.ts` | ALIGN/LANDING ウィンドウの境界動作 |

### 4.2 移植時の注意点（落とし穴）

1. **位相の内部表現**は [-0.5, 1)。「拍頭直前のオンセットを次の拍として数え、位相を少し負に保つ」動きが nextBeatAtMs と位相引き寄せの要。単純な [0,1) 実装に直すと着地アンカーがずれる。
2. **テンポ推定は8秒の窓が埋まるまで一切出ない**（bpm null、confidence 0）。ただし pulse は窓が埋まる前からオンセットで立つ。
3. **自己相関のピーク選択は「最良の 0.7 倍以上で最短」**。最大ピークをそのまま採ると半分のテンポにロックする。
4. **小節番号は付け替えでジャンプさせない**（barOrigin の再計算）。UI 側は bar の単調性を前提にしている（breathe の周期など）。
5. **direction は決定的**。Swift 側で `Date` や乱数を混ぜると Expo 版との見た目の一致もテスト照合も壊れる。seed は `"${artist}/${title}"`。
6. **漢字率の閾値は 0.4**（仕様文面の 0.5 ではない）。コメントに理由が残っている。
7. サージ分布は「判定中の区間を分布に入れない（pending で窓1つ遅らせる）」のが肝。これを省くと初回コーラスがサージにならない。
8. 無音でも拍グリッドは進むが、舞台の小節表示は凍結する。エンジンと舞台で扱いが違う点に注意。
