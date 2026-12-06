# Expo版 MUSICAGE 調査メモ：設定・質感シェーダ・舞台表示（Swift移植仕様）

調査対象：`~/workspace/projects/musicage/`（Expo SDK 57 / React Native / Skia SkSL）。読み取りのみで調査した。
調査日：2026-12-01。対象ファイルは本文中にパスで明記する。

要点を先に：

- 永続化されるユーザー設定は **1項目だけ**（`autoRecognize`）。質感・書体・配色はユーザー設定ではなく、曲ごとに演出層（`SongDirection`）が決める値で、設定画面には出ない。
- 質感シェーダは4種（paper / grain / void / scan）で、全種が共通プリアンブル（ランプ＝一つの光だまり＋枠＋拍リフト）の上に「素材（乗算係数）」だけを差し替える構造。paper は Swift/Metal 移植済み（スパイク）。本メモは未移植の grain / void / scan の SkSL 全文と、paper との構造差を残す。
- 常時表示の作法は2つ：聴取中だけ画面点灯維持（`expo-keep-awake`）、文字レイヤー全体の焼き付き回避ドリフト（±8px、周期73秒／113秒の Lissajous 風）。

---

## 1. 設定項目

### 1.1 一覧（`src/settings/settingsStore.ts`、全40行）

| キー名 | 型 | 既定値 | UI上の意味 | 永続化先 |
|---|---|---|---|---|
| `autoRecognize` | `boolean` | `true` | 「曲の自動読み取り」。曲が終わった後や、無音のあとに音が戻ったとき、自動で ShazamKit 照合を再実行するか | 端末内ファイル `musicage-settings.json`（アプリの Documents ディレクトリ直下） |

これ以外の設定項目は存在しない。質感・フォント・パレット・テンポ感は設定ではなく `SongDirection`（§3.2）で曲ごとに決まる。

### 1.2 永続化の実装（`settingsStore.ts`）

- 書き出し：`expo-file-system` の `new File(Paths.document, 'musicage-settings.json')`。無ければ `file.create()` してから `file.write(JSON.stringify(s))` で **オブジェクト全体を1つの JSON として上書き**。成功で `true`、例外で `false` を返す（`saveSettings`）。
- 読み込み（`loadSettings`）：ファイルが無ければ既定値。JSON を parse し、`autoRecognize` が `boolean` のときだけ採用、それ以外（壊れた JSON、型不一致、余分なキー）は既定値 `{ autoRecognize: true }` に落とす。例外時も既定値。**未知キーは保持されない**（読み込み時に `{ autoRecognize }` だけを再構成する）。
- Swift 移植時の対応：忠実に写すなら「Documents（または Application Support）内の `musicage-settings.json` に `{"autoRecognize": bool}` を書く」が等価。UserDefaults 1キーでも挙動は同じになるが、ファイル形式まで合わせるなら JSON ファイル方式にする。

### 1.3 状態管理（`src/settings/useSettings.ts`、全36行）

- `useSettings()` が `{ settings, ready, update }` を返す。初期状態は既定値、`ready=false`。マウント時に `loadSettings()` を1回読み、読み終わってから `ready=true`。
- `update(patch: Partial<Settings>)`：最新値（`useRef` で保持）に patch をマージして即座に state へ反映し、その後 `saveSettings` を await。**保存失敗は非致命**：そのセッション中は値が効いたままになる。
- 消費側のガード（`src/app/MusicageApp.tsx`）：
  - 自動読み取りの発火条件は `enabled: ready && settings.autoRecognize && ear.kind === 'native' && ear.status === 'listening'`。`ready` を含めるのは「保存済みの OFF が読み込まれる前に既定値 ON で発火しない」ため。
  - トグル操作 `toggleAutoRecognize` も `ready` 前は無視する（読み込み前の更新は後から読み込んだ値に上書きされるため）。

### 1.4 設定 UI（`src/components/SettingsSheet.tsx`）

- 下から出るモーダルシート（`Modal animationType="slide" transparent`）。見出し「設定」15pt・字間2、クローム書体（§3.3 の Zen Kaku Gothic New、未ロード時はシステムフォント）。
- 行：ラベル「曲の自動読み取り」14pt ＋ `Switch`（thumb＝ink、track ON＝accent、OFF＝border）。下に説明文 12pt／行高19：「曲が終わった後や無音のあとに音が戻ったとき、自動で曲を読み取ります。」
- シート末尾に開発用読み出し（現在曲のパターン選択 `patternReading`）が付くことがあるが、これは表示専用で設定ではない。
- 色はすべて舞台パレット由来の `ChromeTheme`（`src/theme/chrome.ts`）：`surface = mix(background, ink, 0.06)`、`scrim = background の alpha 0.6`、`inkMuted = mix(ink, background, 0.45)`、`border = mix(ink, background, 0.65)`、`pressed = accent の alpha 0.18`。

---

## 2. 質感シェーダ（`src/textures/`）

### 2.1 全体構造

```
TEXTURE_SKSL_PRELUDE（textureShader.ts）＋ テクスチャ本体（paper.ts / grain.ts / void.ts / scan.ts）
        ↓ Skia.RuntimeEffect.Make（compileTextureEffect、遅延コンパイル＋キャッシュ）
TextureBackground.tsx が全画面 Canvas の Fill + Shader として描く
```

- 種別は型 `Texture = 'paper' | 'grain' | 'void' | 'scan'`（`src/direction/types.ts` 24行）。
- コンパイルはモジュール読み込み時には行わない（アプリ起動を巻き込まないため）。初回使用時にコンパイルし、失敗（`null`）も含めて `Map` にキャッシュ。失敗時は `TextureBackground` がパレット背景色の単色 Fill にフォールバックする。「質感は装飾で、失敗しても舞台は出す」が原則。
- 全テクスチャ共通の合成順は **`col = surface(uv) * material` → `col += beatLift(uv)` → `col *= frame(uv)` → `dropDip` でクランプして出力**。void だけ `surface` の代わりに自前の `voidSurface` を使う（§2.5）。
- 全テクスチャに「2つの顔」がある：静かな顔（calm）と活発な顔（lively）。`energyBlend()`（iEnergy の smoothstep 0.35→0.85）でクロスフェードする。両顔は平均が一致するよう作られており、混ぜても画面の平均輝度は動かない（stage 6 の決まり）。

### 2.2 選択規則（どの曲でどの質感になるか）

ユーザー設定ではない。曲の演出 `SongDirection.texture` で決まる。

- ルールベース演出（`src/direction/ruleBasedDirector.ts` 285–291行）：歌詞全文を `paletteFamilyFor(lines, seed)`（`src/direction/palettes.ts`）に渡し、当たった配色ファミリーの `texture` をそのまま採用。`tempoFeel` は固定 `'sway'`、`idleGlyphs` は既定 `'0123456789○△□＝ー'`。
- ファミリーと質感の対応（`palettes.ts`）：

| ファミリー | 辞書（歌詞に部分一致、各行で語ごとに1回まで数える） | texture |
|---|---|---|
| sumi 墨と朱 | （なし＝既定候補） | paper |
| ai 藍と月 | 夜・月・星・闇・眠・夢・影・窓・静 | void |
| sabi 鉄錆 | 街・鉄・錆・機械・駅・煙・線路・工場・ビル・車 | scan |
| umi 深海 | 海・雨・水・波・涙・青・川・潮・泳 | grain |
| kohaku 琥珀 | 光・朝・夜明け・太陽・金・炎・火・燃・暁 | paper |
| hana 緋と花 | 花・桜・春・恋・唇・甘・薔薇・色 | grain |
| koori 氷 | 雪・白・冬・氷・透・凍・息・銀 | void |
| midori 翠 | 森・木・草・風・緑・土・山・葉・野 | paper |

  選定：ヒット数が最大のファミリー。同点なら「最初のヒット行が早い方」、次に表の順。全ヒット0なら seed（曲の識別子）の FNV-1a ハッシュで8ファミリーから1つを決定的に選ぶ。
- 演出が無い（未認識）ときの舞台側フォールバックは `texture = songDirection?.texture ?? 'grain'`（`LyricStage.tsx`）。パレットは `DEFAULT_PALETTE`（background `#0B0B0C` / ink `#F2EFE6` / accent `#D7263D` / accentHigh `#FF4D5E`）。
- 外部（Claude API 演出など）から来た演出は `validateDirection.ts` で `['paper','grain','void','scan']` のいずれかであることを検証してから採用する。

### 2.3 共通プリアンブル全文（`src/textures/textureShader.ts` の `TEXTURE_SKSL_PRELUDE`）

移植ではこのプリアンブルが全テクスチャの土台になる。定数は TS 側の `SURFACE_CONSTANTS` から文字列テンプレートで埋め込まれる（下記は埋め込み後の実効値で注記）。

```glsl
uniform float2 iResolution;
uniform float  iTime;
uniform float  iPulse;
uniform float  iEnergy;
uniform float  iLow;
uniform float  iMid;
uniform float  iHigh;
uniform float  iConfidence;
uniform float  iDrop;
uniform float3 iBackground;
uniform float3 iInk;
uniform float3 iAccent;
uniform float2 iFocus;
uniform float3 iLight;
uniform float  iLamp;

// The recognition drop: the frame sinks towards black by iDrop and comes
// back (iDrop is 0 at every other time).
float3 dropDip(float3 col) {
  return col * (1.0 - clamp(iDrop, 0.0, 1.0));
}

float hash21(float2 p) {
  p = fract(p * float2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}

float vnoise(float2 p) {
  float2 i = floor(p);
  float2 f = fract(p);
  float2 u = f * f * (3.0 - 2.0 * f);
  float a = hash21(i);
  float b = hash21(i + float2(1.0, 0.0));
  float c = hash21(i + float2(0.0, 1.0));
  float d = hash21(i + float2(1.0, 1.0));
  return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm3(float2 p) {
  float v = 0.0;
  float a = 0.5;
  for (int i = 0; i < 3; i++) {
    v += a * vnoise(p);
    p = p * 2.03 + float2(17.1, 9.2);
    a *= 0.5;
  }
  return v;
}

// The lamp's pool: 1 at iFocus, falling to 0 at LAMP_RADIUS screen widths.
// Isotropic: y is scaled by the aspect so the pool is round on screen.
float lampPool(float2 uv) {
  float2 d = (uv - iFocus) * float2(1.0, iResolution.y / iResolution.x);
  return 1.0 - smoothstep(0.0, 1.0 /* LAMP_RADIUS */, length(d));
}

// The lamp's strength at the pool's centre: base with the lamp shut, plus
// LAMP_GAIN fully open.
float lampStrength(float base) {
  return base + 0.0375 /* LAMP_GAIN */ * clamp(iLamp, 0.0, 1.0);
}

// The surface: the ground plus the lamp's colour in its pool. The centre
// takes LAMP_BASE with the lamp shut and LAMP_BASE + LAMP_GAIN fully open.
float3 surface(float2 uv) {
  return iBackground + iLight * (lampPool(uv) * lampStrength(0.08 /* LAMP_BASE */));
}

// The frame: the corners sink by FRAME_DARK so the sheet has an edge.
float frame(float2 uv) {
  float d = length(uv - 0.5);
  return 1.0 - smoothstep(0.35, 0.8, d) * 0.45 /* FRAME_DARK */;
}

// The beat: a lift in the lamp's colour, inside the pool only, gated by the
// beat confidence, at most PULSE_LIFT at the pool's centre. Never full-frame.
float3 beatLift(float2 uv) {
  float gate = clamp(iPulse * iConfidence, 0.0, 1.0);
  return iLight * (lampPool(uv) * gate * 0.02 /* PULSE_LIFT */);
}

// The crossfade weight between a texture's calm face (0) and its lively face
// (1). iEnergy is a slow follower, so this never reads as a switch; below the
// low end the calm face shows unchanged, above the high end the lively one.
float energyBlend() {
  return smoothstep(0.35, 0.85, clamp(iEnergy, 0.0, 1.0));
}

// Linear crossfade of the two faces. Each texture's faces are materials
// (multipliers on the surface) built around the same mean, so mixing them
// leaves the frame's mean where it was.
float3 blendTextures(float3 calm, float3 lively, float t) {
  return mix(calm, lively, clamp(t, 0.0, 1.0));
}
```

定数の正本（`textureShader.ts` の `SURFACE_CONSTANTS` / `TEXTURE_BLEND_RANGE`）：

| 定数 | 値 | 意味 |
|---|---|---|
| `LAMP_BASE` | 0.08 | ランプ消灯時（無音時）のプール中心の強さ |
| `LAMP_GAIN` | 0.0375 | ランプ全開時に中心へ上乗せされる強さ |
| `LAMP_RADIUS` | 1.0 | プールが0になる距離（画面幅単位、等方） |
| `FRAME_DARK` | 0.45 | 枠：隅が `1 - FRAME_DARK` 倍まで沈む量 |
| `PULSE_LIFT` | 0.02 | 拍リフトの最大量（プール中心、full pulse 時） |
| blend low / high | 0.35 / 0.85 | calm→lively クロスフェードの iEnergy 範囲 |

注意：`iInk` / `iAccent` はプリアンブルで宣言されるがテクスチャ本体は読まない（歌詞レイヤー用）。テクスチャが読む色は `iBackground` と `iLight` だけ。

### 2.4 uniform の決め方（`src/textures/TextureBackground.tsx`）

| uniform | 値の出所・決め方 |
|---|---|
| `iResolution` | `[width, height]`（舞台ビューの pt サイズ） |
| `iTime` | フレームコールバックで加算する秒時計。`% 3600` で巻き戻し（長時間セッションの float 精度対策）。reduced motion では 0 に固定（grain が凍る、scan の這いが止まる） |
| `iPulse` / `iEnergy` / `iLow` / `iMid` / `iHigh` / `iConfidence` | 親（LyricStage の `beatValues`）の共有値をそのまま読む。未駆動時の既定：low/mid/high＝0、confidence＝1（無ゲート）、energy/pulse は親必須 |
| `iDrop` | 認識ドロップ発生時刻 `dropAtMs` と舞台時計の差から `dropDip(sinceMs)`（TS版、§2.7）。ドロップ無し・reduced motion では 0 |
| `iBackground` | パレット `background` を 0..1 RGB 化。パレット変更時は目標値へ一次フォロワ（時定数 `COLOR_TAU_MS=400ms`）で追従。reduced motion では即時 |
| `iLight` | ランプ色＝`palette.light`、無ければ `mixHex(ink, accent, 0.4)`（`lightHexFor`）。追従は iBackground と同じ |
| `iInk` / `iAccent` | サージで変調して渡す：`iInk = mixRgb(ink, accentHigh, surge * 0.15)`（`INK_TINT_MAX=0.15`）、`iAccent = mixRgb(accent, accentHigh, surge)`。ただしテクスチャ本体は未使用 |
| `iFocus` | ランプ中心（uv）。舞台が「現在の行の bounds 中心」を書く（§3.4）。フォロワ時定数 `FOCUS_TAU_MS=600ms`。未駆動時の休息位置 `IDLE_FOCUS = (0.5, 0.42)` |
| `iLamp` | ランプ開度 0..1。目標値 `lampTarget(silence, energy)`＝無音（silence≥0.5）で 0、それ以外は `0.3 + 0.7 * clamp01(energy)`。フォロワ時定数 `LAMP_TAU_MS=800ms`。reduced motion では `REDUCED_MOTION_LAMP = 0.3` に固定 |
| `iEnergy` の素性 | 拍エンジンの 400ms フォロワ。耳の RMS（dBFS −72..−12 を線形化して平方根）を追う値で、演奏中は 0..1 の上半分に居がち（textureShader.ts のコメント） |

フォロワの式（`surfaceModel.ts` の `followToward`、TS 版がシェーダ側数値の検証用ツインも兼ねる）：

```
current + (target - current) * (1 - exp(-dtMs / tauMs))
```

`surfaceModel.ts` はプリアンブルの `lampPool / surface / frame / beatLift` と void の `voidSurface` を TS で再実装した検証用ツインで、数値目標はテスト（`surfaceModel.test.ts`）で固定されている。Swift 側は `Packages/MusicageCore/Sources/MusicageCore/SurfaceModel.swift` に移植済み。

### 2.5 grain（`src/textures/grain.ts`、本体 SkSL 全文）

フィルムグレイン。毎フレーム変わる微細な粒（ピクセルごとに hash 1回）。素材は乗算係数で、平均1のゼロ平均ノイズ。高音域（iHigh、シンバル／ハット）で粗くなる。reduced motion では iTime=0 固定で凍結。

```glsl
// Calm face: per-pixel film grain.
float3 grainCalm(float2 fragCoord) {
  float g = hash21(fragCoord + fract(iTime) * 13.0) - 0.5;
  return float3(1.0 + g * (0.14 + 0.10 * iHigh));
}

// Lively face: the grain gathers into 24 x 1 px streaks (one hash per cell),
// still refreshed every frame and still zero-mean.
float3 grainLively(float2 fragCoord) {
  float g = hash21(fragCoord + fract(iTime) * 13.0) - 0.5;
  float2 cell = float2(floor(fragCoord.x / 24.0), fragCoord.y);
  float streak = hash21(cell + fract(iTime) * 13.0) - 0.5;
  return float3(1.0 + mix(g, streak, 0.65) * (0.14 + 0.10 * iHigh));
}

half4 main(float2 fragCoord) {
  float2 uv = fragCoord / iResolution;

  float3 col = surface(uv) * blendTextures(grainCalm(fragCoord), grainLively(fragCoord), energyBlend());
  col += beatLift(uv);
  col *= frame(uv);
  return half4(half3(clamp(dropDip(col), 0.0, 1.0)), 1.0);
}
```

- 核の式：`1.0 + (hash21(fragCoord + fract(iTime)*13.0) - 0.5) * (0.14 + 0.10 * iHigh)`。
- lively 顔は粒が 24×1px の横ストリークに集まる（scan へ寄る中間形）。`mix(g, streak, 0.65)`。
- 両顔とも hash 1〜2回／ピクセルと安いので常時両方を評価する。

### 2.6 void（`src/textures/void.ts`、本体 SkSL 全文）

漆・虚空。**素材を持たない**（calm 顔は係数 1）。代わりにランプそのものが鋭い：プールを `pow(pool, 1.6)` で中心へ集め、消灯時ベースを共有の 0.08 でなく `0.09` にする（ゲインは共有の `LAMP_GAIN`）。lively 顔は時間でゆっくり回る平面の傾き ±0.03（フレーム半幅あたり）で、フレーム平均ゼロ。

```glsl
// The void's sharp lamp: the pool gathered to its centre, a stronger base.
float3 voidSurface(float2 uv) {
  float pool = pow(lampPool(uv), 1.6 /* VOID_LAMP.POWER */);
  return iBackground + iLight * (pool * lampStrength(0.09 /* VOID_LAMP.BASE */));
}

// Calm face: bare lacquer.
float3 voidCalm(float2 uv) {
  return float3(1.0);
}

// Lively face: a slow, zero-mean lean of the field.
float3 voidLively(float2 uv) {
  float2 d = uv - 0.5;
  float a = iTime * 0.08;
  float tilt = dot(d, float2(cos(a), sin(a))) * 0.06;
  return float3(1.0 + tilt);
}

half4 main(float2 fragCoord) {
  float2 uv = fragCoord / iResolution;

  float3 col = voidSurface(uv) * blendTextures(voidCalm(uv), voidLively(uv), energyBlend());
  col += beatLift(uv);
  col *= frame(uv);
  return half4(half3(clamp(dropDip(col), 0.0, 1.0)), 1.0);
}
```

定数：`VOID_LAMP = { BASE: 0.09, POWER: 1.6 }`（`void.ts` で TS 定数として定義し、SkSL へ文字列埋め込みされる。Swift では定数として持つ）。

### 2.7 scan（`src/textures/scan.ts`、本体 SkSL 全文）

CRT 走査線。ノイズなし。2px 周期（1px 暗・1px 明）で、位相が拍パルスでずれる。線の深さは中音域（iMid）で深くなる。素材の平均は 0.91..0.85（半分の行が暗いため 1 にはならない）。

```glsl
// 1 px dark, 1 px light; a full pulse shifts the pattern by one line.
float scanDark(float2 fragCoord) {
  return step(1.0, mod(fragCoord.y + clamp(iPulse, 0.0, 1.0) * iConfidence, 2.0));
}

// Calm face: even lines.
float3 scanCalm(float2 fragCoord) {
  return float3(1.0 - scanDark(fragCoord) * (0.18 + 0.12 * iMid));
}

// Lively face: the lines are dashes of uneven depth that crawl sideways.
float3 scanLively(float2 fragCoord) {
  float2 cell = float2(floor((fragCoord.x + iTime * 8.0) / 12.0), floor(fragCoord.y / 2.0));
  float weight = 0.5 + hash21(cell);
  return float3(1.0 - scanDark(fragCoord) * weight * (0.18 + 0.12 * iMid));
}

half4 main(float2 fragCoord) {
  float2 uv = fragCoord / iResolution;

  float3 col = surface(uv) * blendTextures(scanCalm(fragCoord), scanLively(fragCoord), energyBlend());
  col += beatLift(uv);
  col *= frame(uv);
  return half4(half3(clamp(dropDip(col), 0.0, 1.0)), 1.0);
}
```

- 核の式：暗行判定 `step(1.0, mod(y + clamp(iPulse,0,1) * iConfidence, 2.0))`、深さ `0.18 + 0.12 * iMid`（18〜30%）。
- lively 顔は 12×2px セルごとのダッシュ（重み 0.5〜1.5、平均1）で、横へ 8px/秒で這う。hash 1回／ピクセルなので両顔常時評価。

### 2.8 paper との構造の違い（`src/textures/paper.ts`、Swift/Metal 移植済み）

paper 本体は既存の Metal 移植（`App/MusicageSpike/Glyph/TextureShaders.metal`）が正なので全文転載は省くが、他3種との構造差は次で固定する：

| 観点 | paper | grain | void | scan |
|---|---|---|---|---|
| 素材の素性 | fbm3 の繊維＋vnoise の斑＋簀目（laid lines） | hash ノイズ | **素材なし（係数1／傾きのみ）** | 規則的な横線（ノイズなし） |
| 地（surface） | 共有 `surface()` | 共有 `surface()` | **自前 `voidSurface()`**（pow 1.6、base 0.09） | 共有 `surface()` |
| 使う帯域 uniform | iLow（繊維の伸び） | iHigh（粗さ） | なし（iTime のみ、傾きの回転） | iMid（線の深さ）、iPulse×iConfidence（位相） |
| 時間依存 | なし（静的。iTime は drop 経由のみ） | 毎フレーム更新 | 傾きが 0.08 rad/s で回転 | ダッシュが 8px/s で這う |
| 両顔の評価 | **クロスフェード外は片顔だけ**（fbm3 が高コスト＝vnoise 3回・hash 12回／ピクセルのため、uniform 由来の分岐で片方を省く） | 常時両顔 | 常時両顔 | 常時両顔 |
| 追加の乗算 | `paperLaid`：6px 周期、下半分が 3% 暗い（シート全体の平均 0.985） | なし | なし | なし（線自体が素材） |
| 素材の平均 | 1（laid を除く） | 1 | 1 | 0.91..0.85 |

paper の核の式（参考、詳細は Expo `paper.ts` と Metal 移植を参照）：

- calm：`(1.0 + (fbm3(fragCoord * float2(0.006, mix(0.045, 0.03, iLow))) - 0.4375) * 0.45) * (1.0 + (vnoise(fragCoord * 0.004 + float2(31.0, 7.0)) - 0.5) * 0.08)`
- lively：繊維の縦スケールを `mix(0.07, 0.055, iLow)` に締め、fbm 平均 0.4375 のまわりにコントラスト 1.6 倍、斑は平均（係数1）に固定。
- fbm3 の平均は `0.5 * (0.5+0.25+0.125) = 0.4375`。両顔ともこの平均中心で作られ、クロスフェードで平均が動かない。

### 2.9 認識ドロップの減光（全テクスチャ共通、`textureShader.ts` の `dropDip` TS版）

- `DROP_DIP_MS = 500`、アタック 80ms：発生から 80ms で黒へ沈み（`sinceMs/80`）、その後 500ms までに線形回復（`1 - (sinceMs-80)/420`）。範囲外は 0。1回だけの遷移で、繰り返し点滅にはしない。
- シェーダ側は最終色に `(1 - clamp(iDrop,0,1))` を掛けるだけ（プリアンブル参照）。

---

## 3. 舞台表示（`src/typesetting/`、`src/display/`、`src/theme/`）

### 3.1 レイヤー構成（`LyricStage.tsx`、`MusicageApp.tsx`）

下から順に：

1. `TextureBackground`（全画面 Canvas、質感シェーダ。§2）
2. 舞台 Canvas（Skia）：ビジュアライザ帯 → 退場中レイヤー → 現在行の装飾（Ornament）→ 拍頭グロー（強調字のみ、reduced motion 時は無し）→ **現在行（接地シャドウ付き GlyphLayer）** → 前後コンテキスト行 → 名板／歌詞シートの付随要素 → idle 構成（時計）
3. クローム（React Native 側）：左上にワードマーク「MUSICAGE」12pt・字間5、右上に状態ドット＋状態語。下方に操作ボタン群。舞台の空き地タップで操作群を隠す（没入）。

レイアウト計算は JS スレッドで「source／viewport／書体が変わったときだけ」（idle 時計は1秒ごと）行い、毎フレームの動きは UI スレッド側で時計と拍の共有値から導出する。毎フレーム React を再レンダーしないのが決まり（リポジトリ `AGENTS.md` の製品の決まり）。

### 3.2 現在の行の出し方

- 行の決定：同期歌詞ではスケジューラ（`src/sync/lineScheduler.ts` の `ScheduledLine`）が現在行インデックス `index` と開始時刻 `startedAtMs`（`performance.now()` 系の舞台時計）を出す。舞台は `lines[index]` のテキスト（trim 済み、空なら何も出さない）と、その行の `LineDirection`（`songDirection.lines[index]`、不足時はフォールバック：gothic ではなく CONTEXT 既定＋ size `m`・縦書き）を取る。
- 1行だけが主役として大きく出る。前後の行は「コンテキスト行」として小さく添える（§3.5）。行が切り替わると旧行は退場レイヤーとして残り、演出（entrance の裏返し）で消える。
- 入場・保持の動きは行ごとの `LineDirection` が決める：`entrance`（cut / drop / rise / scatter / trace / fade / print / gather / slide）、`hold`（still / pulse / drift / shake / breathe）。持続時間の表は `motion.ts` の `ENTRANCE_DURATION_MS`（例：drop/rise 420ms、scatter 600ms、fade 300ms、print は1字160ms＋字間70ms・全体最大900ms、gather 700ms、slide 360ms）。拍に錨を打った入場は拍頭に着地する。
- 接地シャドウ：現在行だけに、背景色 alpha 0.6、dy=2、blur=3 のぼかし影を1レイヤーで付ける（`LINE_SHADOW_*`）。コンテキスト行・キャプション・退場行には付けない。
- 同期できない曲では行を追わず、名板（曲名を大、作者を小）や歌詞シート（プレーン歌詞全文を静かに出す）に落ちる。「同期歌詞」等のラベルは描かない（製品の決まり）。

### 3.3 書体とサイズの決め方

書体（`src/typesetting/fonts.ts`）：同梱 TTF は7ファイル・6キー。Skia 側で舞台用、React Native 側でクローム用に同じファイルを別々に読む。

| FontKey | ファイル | bold の扱い |
|---|---|---|
| `mincho` | ShipporiMincho-Regular.ttf | regular と同一（合成太字なし） |
| `mincho-old` | ZenOldMincho-Regular.ttf | 同上 |
| `gothic` | ZenKakuGothicNew-Regular.ttf ＋ ZenKakuGothicNew-Bold.ttf | **唯一 bold 実ファイルあり** |
| `gothic-heavy` | DelaGothicOne-Regular.ttf | regular と同一 |
| `gothic-round` | ZenMaruGothic-Regular.ttf | 同上 |
| `brush` | YujiSyuku-Regular.ttf | 同上 |

- `resolveFontSource(key, weight)`：weight が `bold` で bold ファイルがある場合だけ bold、それ以外は regular（バリアブルフォントは Skia が既定インスタンスしか出さないため静的2ファイル持ち）。
- 7ファイル全てが揃うまで舞台書体は `null`（舞台はフォント無しでは描かない）。クローム側（`src/theme/chromeFonts.ts`）は未ロード時はシステムフォント＋fontWeight 700/400 で代用し、待たない。
- どの書体で出すかは行ごとの `LineDirection.font / weight`（演出層が曲・行ごとに決める。1曲で書体は2種まで＝製品の決まり）。コンテキスト行とキャプションは常時 `gothic regular`。idle 時計は時刻が `CLOCK_TIME_FACE`、秒・日付・キャプションが `CLOCK_TEXT_FACE`（`idleComposition.ts`）。
- 計測は advance（送り幅）基準で、インクの外接矩形では測らない（`fontMeasure.ts` の `advanceMeasure`）。Swift 側は Core Text 実測に置き換え済み（`Packages/MusicageTypeset`）。

サイズ（`src/typesetting/layout.ts` の `SIZE_RATIO`）：画面幅に対する比率で決める（pt は画面幅依存）。

| Size | xs | s | m | l | xl |
|---|---|---|---|---|---|
| 比率 | 0.045 | 0.06 | 0.08 | 0.11 | 0.16 |

- `sizePx = viewport.width * SIZE_RATIO[direction.size]`。強調字（`direction.emphasis` のインデックス）は1段大きいサイズになる。
- 収まり：2列（縦書き）／2行（横書き）を超える場合は1段ずつサイズを下げて再レイアウトし、`xs` では何列でも許す（`layoutLine`、`MAX_WRAPPED_LINES=2`）。
- 印刷領域（`printArea`）：左右マージン 24pt。上は safe area inset＋予約帯 28pt（ワードマーク行）＋24pt。下は操作帯（下 inset＋130pt）とキャプション行（gothic xs のベースライン、操作帯の12pt上）を避ける。キャプションの ascent 分だけ下端を調整する。
- 縦書き：1字＝`sizePx` の正方セルを上から積む。列は中央から左へ `sizePx * 1.4` 間隔。英数・括弧・長音など（正規表現 `ROTATED_IN_VERTICAL`）は90°回転、読点・句読点は右上へ `sizePx/2` ずらして直立。
- 横書き：行間 `sizePx * 1.3`、ブロック全体を印刷領域の上下中央に置く。
- 配置（`direction.placement`、任意）：center／四隅へブロック全体を寄せる。無指定は古典配置（縦＝中央列・上詰め、横＝左詰め・上下中央）。
- 装飾（`direction.ornament`：none / rule / frame / grid / circle / numeral）が場所を取る分、行の領域は `lineArea` で差し引かれる。

### 3.4 ランプの焦点（質感側との接続）

- 舞台は現在の行の bounds 中心を uv 化して `TextureBackground` の `focus` へ書く（行が替わる・idle になる・viewport が変わるときだけ書く）。歌詞シートでは見出しでなく本文全体の bounds 中心。idle では時計自身の焦点、それも無ければ IDLE_FOCUS `(0.5, 0.42)`。
- 背景側は FOCUS_TAU 600ms のフォロワでランプを滑らせる（§2.4）。つまり「光は現在の行について行く」。

### 3.5 コンテキスト行（前後の行）

- 前行・次行を gothic xs・横書きで添える。不透明度 0.5（`CONTEXT_OPACITY`、ランプの半影に置く意図）。色は ink をランプ色へ寄せた単色で平たく（シャドウなし）。傍に accent の小ルール（10×2px、字から6px）。
- 現在行との間隔 28px（`CONTEXT_GAP`）。横書き主行なら前行は右揃えで上、次行は左揃えで下。縦書き主行なら前行は右側、次行は左側に置き、側方に xs 2字分以上の余地が無ければ横書き配置に落とす。最終的に印刷領域内へクランプする。
- 現在行の size が `xl` のときはコンテキスト行を出さない。

### 3.6 焼き付き回避ドリフト（`src/display/useBurnInDrift.ts`、全69行）

- 対象：**文字レイヤー全体**。`MusicageApp` で舞台（LyricStage）＋ワードマーク＋操作群を包む `Animated.View`（testID `text-layer`）に transform として適用する。設定シートはこの外なので動かない。背景の質感 Canvas もこの View の内側（LyricStage 内包）なので一緒に動く。
- 方式：X・Y 独立の往復アニメーション（Lissajous 風）。`Animated.Value` を −1→+1→−1 と `Easing.inOut(Easing.sin)` で往復ループし、`interpolate` で **±8px**（`DRIFT_RADIUS_PX = 8`）に写す。`useNativeDriver: true`。
- 周期：X = 73,000ms、Y = 113,000ms（半周期が片道）。素数的な組み合わせで軌跡が長く繰り返さない。目には気づかない遅さだが OLED の摩耗を分散させる、が狙い（ファイル冒頭コメント）。
- reduced motion ではアニメーションを止め、値を 0 に戻す（静止）。

Swift 移植：`CADisplayLink` か `TimelineView` で `x = 8 * sin` 系の等価カーブを再現するより、Expo と同じ「正弦イージングの往復×2軸、周期73s／113s、振幅8pt」を `View.offset` 相当に適用するのが忠実。SwiftUI の暗黙アニメーションではなく、時刻から決定的に位置を計算する形にすると reduced motion の静止も一貫する。

### 3.7 画面点灯維持（`src/display/useKeepScreenOn.ts`、全32行）

- 実装：`expo-keep-awake` の `activateKeepAwakeAsync(TAG)` / `deactivateKeepAwake(TAG)`。タグは `'musicage-listening'`。
- 有効条件：`useKeepScreenOn(ear.status === 'listening')`（`MusicageApp`）。つまり**マイクが聴取中のときだけ**点灯維持する（レコード1面の間、画面が寝ないため）。
- 解除：聴取が止まる（権限拒否・エラー・ユーザーの停止）と effect の cleanup で即解除、アンマウント時も解除。バックグラウンドのアプリが保持し続けることはない。二重解除防止の `released` フラグあり。
- 失敗は best effort：`activateKeepAwakeAsync` が拒否されても握りつぶし、映像は出す。

Swift 移植：等価は `UIApplication.shared.isIdleTimerDisabled = true/false`。聴取状態に連動させ、聴取停止・画面離脱で必ず `false` に戻すこと。タグ付き多重保持の概念はないので、保持理由が増える場合はカウンタで管理する。

### 3.8 reduced motion の扱い（全体）

OS の「視差効果を減らす」が入ると `reducedMotion` が全層に伝播する：

- 質感：フレームコールバック停止、iTime=0、iLamp=0.3 固定、focus／色は目標値に即時セット、ドロップ減光はスキップ。
- 舞台：舞台時計は進めず（最大値で頭打ち）、入場・グローなどの動きは静止形になる。
- ドリフト：静止（§3.6）。拍メーター等もフレームコールバックを止める。

---

## 4. Swift 移植のファイル対応表

「状態」列：済＝Swift 側に既に対応物がある（スパイク時点）。新規＝これから作る。パスは Swift リポジトリ（`~/workspace/projects/musicage-swift/`）基準。

| Expo ファイル | 役割 | Swift 対応先 | 状態 |
|---|---|---|---|
| `src/settings/settingsStore.ts` | 設定型・既定値・JSON 永続化 | 新規：`SettingsStore.swift`（Documents 内 `musicage-settings.json`、§1.2） | 新規 |
| `src/settings/useSettings.ts` | 読み込み状態（ready）・更新マージ | 新規：`SettingsModel`（`@Observable` 等。ready 前の発火・更新ガード込みで写す） | 新規 |
| `src/components/SettingsSheet.tsx` | 設定 UI（トグル1行＋説明） | 新規：SwiftUI シート（`Toggle` 1行、色は ChromeTheme 相当から） | 新規 |
| `src/textures/textureShader.ts` | 共通プリアンブル、定数、コンパイル／キャッシュ、dropDip、色変換 | `App/MusicageSpike/Glyph/TextureShaders.metal`（プリアンブル＋paper のみ移植済み。grain/void/scan を同ファイルへ追加）＋定数は `Packages/MusicageCore/.../SurfaceModel.swift` 側と一致させる | 一部済 |
| `src/textures/paper.ts` | paper 本体 | `TextureShaders.metal` の paper（移植済み） | 済 |
| `src/textures/grain.ts` | grain 本体（§2.5 全文） | `TextureShaders.metal` へ `grainTexture` として追加。iHigh と iTime が要る（paper 移植時は省略されていた分） | 新規 |
| `src/textures/void.ts` | void 本体＋ `VOID_LAMP` 定数（§2.6 全文） | `TextureShaders.metal` へ `voidTexture` 追加＋定数を Core 側へ | 新規 |
| `src/textures/scan.ts` | scan 本体（§2.7 全文） | `TextureShaders.metal` へ `scanTexture` 追加。iMid が要る | 新規 |
| `src/textures/surfaceModel.ts` | シェーダ数値の TS ツイン、ランプ／焦点フォロワ、lampTarget | `Packages/MusicageCore/Sources/MusicageCore/SurfaceModel.swift` | 済 |
| `src/textures/TextureBackground.tsx` | uniform 駆動（フォロワ群、iTime 巻き戻し、コンパイル失敗時フォールバック） | `App/MusicageSpike/Glyph/PaperTexture.swift`（paper 用ドライバはあり）。製品化時に4質感共用のドライバへ一般化する | 一部済 |
| `src/direction/types.ts` | `Texture` 型、`Palette`、`LineDirection`、`SongDirection`、既定パレット | 新規：Core の型として写す（質感の選択規則の受け皿） | 新規 |
| `src/direction/palettes.ts` | 配色ファミリー8件＋質感対応、辞書マッチ選定、色混合・ランプ色導出 | 新規：Core へ表ごと写す（§2.2 の表が正） | 新規 |
| `src/direction/ruleBasedDirector.ts` | 曲ごとの演出決定（texture はファミリーから） | 新規：Core へ。texture 選定だけなら `paletteFamilyFor` 相当で足りる | 新規 |
| `src/direction/surge.ts` | サージ時の ink/accent 変調（`INK_TINT_MAX=0.15`） | 新規：uniform 計算側（TextureBackground 相当）に含める | 新規 |
| `src/typesetting/LyricStage.tsx` | 舞台の合成（現在行・コンテキスト・焦点・質感の接続） | `App/MusicageSpike/Glyph/GlyphScene.swift` が原型。製品舞台として拡張 | 一部済 |
| `src/typesetting/layout.ts` | SIZE_RATIO、printArea、縦横レイアウト、縮小再試行、配置 | `Packages/MusicageCore/.../SpikeLayout.swift` が原型。printArea／コンテキスト配置は未移植分として追加 | 一部済 |
| `src/typesetting/fonts.ts` | 6書体・7ファイル、weight 解決 | `App/MusicageSpike/SpikeFonts.swift`（原型）。フォント TTF は `Fonts/` から取得する既存の仕組みを使う | 一部済 |
| `src/typesetting/fontMeasure.ts` | advance 計測 | `Packages/MusicageTypeset/Sources/MusicageTypeset/CoreTextMeasure.swift` | 済 |
| `src/typesetting/motion.ts` | 入場・保持の動き、持続時間表、TEMPO_FEEL_FACTOR | `Packages/MusicageCore/.../Motion.swift` | 済（一部） |
| `src/typesetting/GlyphLayer.tsx` / `GlowLayer.tsx` / `Ornaments.tsx` / `idleComposition.ts` / `nameplate.ts` / `plainSheet.ts` | 字の描画・グロー・装飾・idle 時計・名板・歌詞シート | 新規〜GlyphScene 拡張。質感移植の前提ではないが舞台の完全移植には必要 | 新規 |
| `src/display/useBurnInDrift.ts` | 焼き付き回避ドリフト（§3.6） | 新規：舞台ルート View への offset 適用（周期73s／113s、±8pt、reduced motion で静止） | 新規 |
| `src/display/useKeepScreenOn.ts` | 聴取中の点灯維持（§3.7） | 新規：`isIdleTimerDisabled` の聴取状態連動 | 新規 |
| `src/theme/chrome.ts` / `chromeFonts.ts` | クローム色の導出、クローム書体（gothic 2ファイル） | 新規：設定シートや操作系の色・書体。舞台パレットから導出する式ごと写す（§1.4） | 新規 |

### 移植時の注意

- SkSL→Metal の精度：`hash21` は `fract(p * p)` 系で half 精度では壊れる。Metal では全て `float` で計算する（paper 移植の既存メモと同じ）。座標は pt 基準（fragCoord＝iResolution に対するピクセル位置）。実機で粒のスケールが約3倍にずれて見えたら表示スケール倍率を疑う（paper 移植時の既知の確認点）。
- grain は iTime の毎フレーム更新が本質（凍結は reduced motion だけ）。SwiftUI の `Shader` は再描画トリガが要るので、paper 用ドライバの「フレームごとに uniform を作り直す」形を grain/scan/void にも広げること。void の傾きと scan の這いも iTime 依存。
- 色は sRGB の 0..1 数値のまま線形化しない（SkSL の原仕様どおり、paper 移植と同じ）。
- シェーダコンパイル失敗時の単色フォールバック（§2.1）を Swift でも用意する：質感は装飾であり、失敗しても舞台（歌詞）を出す。
- 設定の `ready` ガード（§1.3）は移植でも落とさない：読み込み完了前に既定値 ON で自動読み取りが発火する事故を防ぐためのもの。
