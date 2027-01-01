# MUSICAGE Swift（旧フェーズ 1 スパイク／製品化済み）

この文書はフェーズ 1 スパイクの記録として始まりました。2026-12-01 夜、佐事の指示で Swift 版を試作から製品形へ引き上げ、Expo 版フェーズ 2 相当との機能パリティまで実装しました。製品形の現状は **§8 製品化（2026-12-01）** にあります。§1〜§7 はスパイク期の記録です。

検討書（`musicage-review/swift-migration-study.md`）§5.1 のフェーズ 1 のうち、次の 3 点を実機で試せる形にしたものです。結果は門 G1（Swift 版を続けるか）の判断材料になります。

| 検討書の項目 | このスパイク | 状態 |
| --- | --- | --- |
| (a) 耳を Expo から切り離して単体で動かす | 「耳」タブ。RMS と 3 帯域まで。ShazamKit の照合は後から追加（下記 §7.2） | ビルド済み・実機確認待ち（照合は App ID の ShazamKit App Service 有効化が前提） |
| (b) Core Text で縦組み 1 行を組む | 「字形」タブ。縦組みは Expo 版の自前の規則（案 A）で組む | ビルド済み・実機表示確認済み（2026-12-01）。舞台化（行送り＋入り方の追加）は下記「7. 完成度上げ（2026-12-01 追加）」 |
| (c) 入りと滞留 `pulse` で 60fps を測る | 「字形」タブ。入りは当初 `print` の 1 種、後に 6 種から選択可 | **実機で合格（2026-12-01）**：10 秒平均 60.1 fps、最長フレーム 22.0 ms、長いフレーム 0、判定「合格（55fps 以上）」。字数 31・窓 10.0 秒・mincho 40px |
| (d) 質感シェーダ 1 種を Metal に移す | 当初は対象外。後に `paper` を移植（下記 §7.3） | 移植済み・コンパイル未検証（2026-12-01） |
| (e) 7 書体の計測値を Expo 版と突き合わせる | 「計測」タブと `Golden/advance-golden.json` | Core Text 側は実機計測済み（2026-12-01）。Expo 側は端末外で算出した推定値を投入し、**8 ケース全てで差 0**（下記 §7.4）。残るは Expo 実機での書き出しによる最終確定のみ |

**コンパイル確認済み。** 2026-12-01 に Codemagic 初回ビルド（build 1）が成功し、TestFlight 経由で実機に入っている。同日夜、完成度上げ4項目（ステージ化／ShazamKit 照合／paper シェーダ／計測突き合わせ）を実装し、ビルド3（アプリのビルド番号2、コミット `1288aac`）が成功して App Store Connect へアップロード済み。ビルド2は Metal Toolchain 不在で失敗し、`codemagic.yaml` に `xcodebuild -downloadComponent MetalToolchain` のステップを追加して解消した。App ID の ShazamKit App Service も有効化済み。

## 1. 字形アニメーションと fps

### 画面の中身

- 架空の行（実在曲の歌詞・曲名は使っていない）を、横組みと縦組みで並べて描きます。組みは「横」「縦」「両方」、大きさは 28・40・63（63 は 393pt 幅の画面での `xl` 相当）、行数は 1〜8、書体は同梱の 7 ファイルから選べます。
- 描画は SwiftUI の `TimelineView(.animation)` と `Canvas` です（検討書 §2.2 の案 A）。毎フレーム、すべての字について `Motion.glyphTransform`（`motion.ts` から移植）を呼び、Core Text から一度だけ取り出した字の輪郭を、その変形で塗ります。
- 拍は模擬です。120 BPM の拍頭と、ゆっくりした正弦波の低域を使うので、マイクが無くても毎回同じ場面になります。各行は 4 秒ごとに `print` で入り直し、入り終わった字には `pulse`（字の波）が掛かります。

### 計測の仕組み

画面の上に出る数字は 2 系統です。

| 表示 | 何を数えているか |
| --- | --- |
| 描画 10秒平均 / 1秒平均 最新・最小 / 最長フレーム / 長いフレーム | `Canvas` の描画処理が実際に呼ばれた時刻（`CACurrentMediaTime`）の間隔。合否はこちらで判定する |
| vsync 10秒平均 | `CADisplayLink` の `timestamp` の間隔。メインスレッドが vsync ごとに回れているかの参考値 |

- 10 秒窓の平均は、窓の中のフレーム間隔の平均から出しています。
- 「1 秒平均」は Expo 版の開発用表示（`src/dev/useFrameRate.ts`）と同じ計算で、1 秒たまるごとに「フレーム数 × 1000 ÷ 経過 ms」を出し、直近 10 個を保っています。最小は、その 10 個の中で一番低い値です。Expo 版の数字と同じ物差しで並べられます。
- 「長いフレーム」は、1/60 秒の 1.5 倍（25ms）を超えた間隔の数です。
- 設定を変えた時と、アプリが前面に戻った時は、計測をやり直します（裏にいた間の空白を遅いフレームと数えないため）。

この仕組みで分からないこともあります。

- 描画の呼び出しはメインスレッド側の時刻です。描画サーバーや GPU 側でコマが落ちた場合は、この数字には出ないかもしれません（たぶん）。怪しい時は、画面収録（60fps）のコマ数で確かめます。
- `CADisableMinimumFrameDurationOnPhone` を Info.plist に入れていないため、ProMotion の機種でも 60Hz が上限になります。Expo 版と同じ 60fps の物差しで比べるためです。
- 低電力モードでは 30fps に制限されます。有効な時は画面に警告が出るので、切ってから測ってください。

### 測り方

1. 低電力モードを切る。
2. 「字形」タブを開き、組み・大きさ・行数・書体を下の表の場面に合わせる。
3. 画面をタップして操作パネルを隠す。
4. 窓が 10 秒たまって「判定」が出るまで待ち、数字を読む（画面のスクリーンショットでよい）。

測る場面（最低限）：

| # | 組み | 大きさ | 行数 | 書体 | 見るもの |
| --- | --- | --- | --- | --- | --- |
| 1 | 両方 | 40 | 1 | mincho | 普段の舞台に近い量 |
| 2 | 縦 | 63 | 1 | mincho | 縦組みの `xl` |
| 3 | 横 | 28 | 8 | mincho | 字数の多い場面（負荷の上限側） |
| 4 | 両方 | 40 | 4 | brush | 輪郭の複雑な書体 |

### 合否の物差し

- **合格は、描画の 10 秒平均と、1 秒平均の最小が、どちらも 55fps 以上。** 55fps は設計書 §9.1 の値です。画面の「判定」はこの規則で出しています。
- 場面 1 と 2 で割れたら、検討書のとおり案 B（Core Animation の字ごとの層）に替えて測り直します。場面 3 だけ割れた場合の扱いは、数字を見てから決めます。

## 2. 計測の照合

### 照合の手順

1. 「計測」タブを開くと、`Golden/advance-golden.json` の各ケースを、同梱フォントと Core Text で測った結果が並びます。字ごとの送り幅、ascent・descent、書体に無い字が出ます。
2. 期待値（Expo 版の値）が入っているケースでは、字ごとの差と最大差も出ます。2026-12-01 に Expo 側の推定値（§7.4）を全ケースへ投入済みで、実機の Core Text 計測との差は全ケース 0 と出るはずです。
3. 右上の共有ボタンで、測った値を golden と同じ形式の JSON として書き出せます（`source.kind` が `coretext`）。「ログ」ボタンは同じ内容を端末のログ（subsystem `com.musicage.app.swift`、category `measure`）に出します。
4. Expo 版の値が入ったら、同じ画面で差を読みます。**許容差は次のステップで決めます。** 差が出た時に「Expo 版に合わせて補正する」か「Core Text の値を正とする」かは、見た目の判定なので佐事が決めます（検討書 §2.1）。

### golden JSON の形式

```json
{
  "schemaVersion": 1,
  "source": {
    "kind": "pending | expo-skia | coretext",
    "expoCommit": "値を測った Expo 版のコミット（未投入なら null）",
    "measuredAt": "ISO 8601（未投入なら null）",
    "measuredOn": "測った端末・OS・道具",
    "note": "自由記述"
  },
  "cases": [
    {
      "id": "mincho-date-brackets",
      "fontKey": "mincho",
      "weight": "regular",
      "fontFile": "ShipporiMincho-Regular.ttf",
      "sizePx": 40,
      "text": "（水）１１月",
      "expected": { "advances": [40, 40, 40, 40, 40, 40], "ascent": -35.2, "descent": 4.8 }
    }
  ]
}
```

（上の `expected` の数字は形を示すための例で、実測値ではありません。）

- `advances` は、`text` を JS の `[...text]` と同じくコードポイント単位に分けた 1 字ごとの送り幅です。Expo 版の `advanceMeasure` は 1 字ごとに `getGlyphIDs` → `getGlyphWidths` の合計を返すので、その値をそのまま並べます。Swift 側は `unicodeScalars` で数えます。
- `ascent` は Skia の符号（負）にそろえます。Core Text の `CTFontGetAscent` は正なので、Swift 側で符号を反転して比べます。`descent` はどちらも正です。
- `sizePx` は iOS では pt と同じ値です（React Native の px と Skia のキャンバス単位は pt）。
- `fontKey` と `weight` は Expo 版 `src/typesetting/fonts.ts` の FontKey と太さです。
- 書体に無い字は、Skia と同じく .notdef（グリフ 0）の送り幅を足します。Swift 側はその字を「書体に無い字」として別に表示します。

### 初期値について

フィクスチャは 8 ケース（7 ファイルすべてを 1 回以上使う）入れましたが、当初は **`expected` はすべて `null`** でした。Expo 版の既存テストから転記できる実フォントの値が 1 つも無かったためです。字の計測を扱うテスト（`idleComposition.test.ts` の曜日の重なりのテストと、`LyricStage.test.tsx`）は、どちらも「1 字 = 大きさ」などの架空のフォントで測っていて、Skia で同梱フォントを測った数値は持っていません。

2026-12-01 に §7.4 の方法で Expo 側の推定値を投入しました（`source.kind` は正直に `expo-skia-estimate`）。実機の Expo 書き出しが取れたら、その値で置き換えて `expo-skia` に改めます。

## 3. 耳

1. 「耳」タブで「聴く」を押す。初回はマイクの許可を求められる。
2. 音を流し、RMS と低・中・高の値が動くことを見る。100Hz 付近の低い音なら「低」、1kHz 付近なら「中」が一番大きくなるはずです（パッケージのテストで正弦波を入れて確かめている性質。テストもまだ実行していない）。
3. 「フレーム/秒」が 50 前後になることを見る（48kHz を 960 サンプルずつ区切るので 20ms ごとに 1 フレーム）。
4. 照合（§7.2 を入れたビルド）：「曲を当てる」を押し、周囲の曲が認識されて曲名・アーティストが出ること、Watch にも曲名が届くことを見る。前提として App ID の ShazamKit App Service 有効化（§6 の 1）が要る。

音声はクラスの外に出さず、保存もしません。外に出るのは `EarFrame`（時刻と 4 つの値）とエラーの種類だけで、Expo 版の決まりと同じです。

## 4. 簡略化していること

スパイクなので、次は Expo 版と同じではありません。比べる時はこの差を頭に置いてください。

- 組版は 1 行を 1 段（1 列）で中央に置くだけです。大きさの選び直し、折り返し、中央以外の置き場所、装飾、前後行はありません。縦組みの回転と句読点の寄せ（`verticalOrigin`）は `layout.ts` と同じ式です。
- 拡縮の中心は字の箱の中央にしています。Expo 版の `GlyphLayer` がどこを中心にしているかは確かめていません。
- グローとメーターは描いていません（背景の質感は項目 (d) で `paper` を移植。下記 §7）。
- `Motion.swift` に移した入りは `cut`・`fade`・`print`・`drop`・`rise`・`slide`、滞留は `still`・`pulse` です。退場は入りから導かれる形（`exitForEntrance`）で移しました。テストは `motion.test.ts` の該当ケースを同じ期待値で移しました。`drop` / `rise` のバネは拍頭へのアンカー（`anticipationMs`）なしの形です。

## 5. 未実施事項

- **コンパイルの確認。** クラウドビルド待ちです。初回のビルドでは、コンパイルエラーの修正が何回か要る見込みです（たぶん）。
- **パッケージのテストの実行。** Codemagic の macOS 上で `swift test` が回るようにしてありますが、まだ一度も実行していません。
- **App Store Connect のアプリ登録と Codemagic のアプリ登録。** 佐事の手作業です（下記）。
- **Expo 版の fps の読み取り。** 同じ場面の Expo 版の数字が無いと比べられません。Expo 版は既存の開発用表示で読める範囲に限ります（Expo 版には手を入れないため）。
- **Metal のシェーダ（d）と Expo 版の計測値の投入（e の後半）は §7 で実施。ShazamKit の照合も §7.2 で入れたが、実機確認は App Service 有効化の後。**

## 6. 佐事の手作業

1. Apple Developer で App ID を作る（仮のバンドル ID は `com.musicage.app.swift`。変えるなら `project.yml` と `codemagic.yaml` も合わせて直す）。**§7.2 で ShazamKit 照合を入れたので、この App ID の App Services で ShazamKit を有効化すること**（entitlement キーは無く、有効化はポータル側だけ。Expo 版の `com.musicage.app` は有効化済み）。
2. App Store Connect でアプリ登録を作る。名前は既存の「MUSICAGE」と同じにはできない。
3. 2 の数字の Apple ID を `codemagic.yaml` の `APP_STORE_APPLE_ID` に入れる（空のままだとビルド番号の段で止まるようにしてある）。
4. Apple Developer でこの ID 用の App Store プロファイルを作り、Codemagic の Code signing identities で取り込む。配布用の証明書は既存の物を使える。
5. Codemagic にこのリポジトリをアプリとして追加し、`ios-testflight` を手動で開始する。App Store Connect の連携は既存の「Pocket Agent ASC」を使う。
6. TestFlight から入れて、上の 1〜3 の手順で測る。

## 7. 完成度上げ（2026-12-01 追加）

スパイクの合格を受けて、Expo 版との差を縮める作業を足した記録です。いずれもコンパイル未検証（この環境に Swift ツールチェーンが無いため、次の Codemagic ビルドで初めて確かめます）。

### 7.1 字形のステージ化

- 「字形」タブに「見せ方」を追加：**舞台**（既定）と**並べる**（従来の行列配置、fps 計測の場面はこちら）。
- 舞台は、創作の仮歌詞 8 行の台本（`StageScript`、実在曲の歌詞・曲名は使っていない）を 1 行ずつ中央に置き、4 秒ごとに入れ替える。各行は選んだ入りで入り、`pulse` で滞留し、入りから導かれる退場（`Motion.exitForEntrance`）で去る。Expo 版の核（行の入れ替え＋入り／退場の語彙）の最小移植。
- 入りは `print`・`fade` に加えて `slide`・`rise`・`drop` を `motion.ts` から移植（`cut` と合わせて 6 種を UI で切替）。`drop` / `rise` のバネは拍頭アンカーなしの形。未移植は `scatter`・`trace`・`gather` の入りと `shake`・`breathe`・`drift` の滞留。
- 前後行の表示、大きさの選び直し、演出（ディレクター）はまだ無い。

### 7.2 耳への ShazamKit 照合

- `MusicageEar` に照合を追加（`EarListener.startMatching` / `cancelMatching`、結果は `EarMatch` の素の値だけ）。方式は Expo 版ネイティブモジュールと同じ **SHSession + `matchStreamingBuffer`**：既存の単一タップのバッファを、照合中だけ `MatchSink` 経由でセッションにも流す。`SHManagedSession` は自前で録音を始めてこのエンジンとオーディオセッションを取り合うため不採用。
- エラーコードは Expo 版の契約と同じ（`match_timeout` / `match_failed` / `invalid_match`、タイムアウトは Expo 版 `useEarRecognition` と同じ 20 秒）。ミス（該当なし）はエラーにせず照合を続けるのも Expo 版どおり。
- 「耳」タブに「曲を当てる」を追加。当たると曲名・アーティストを表示し、Watch へ `WatchNowPlaying(state: "matched", title, artist)` を送る（WATCH.md の選択肢 (a) の実施）。歌詞 1 行は送らない：`SHMediaItem` に歌詞は無く、Expo 版は LRCLIB から曲名・アーティストで引いているため、歌詞の取得は本移植の範囲外。
- 設定まわり：ShazamKit は **entitlement キーが無い**（App ID の App Service 有効化のみ）ので entitlements ファイルは作らない。`project.yml` にその旨のコメントと、マイク用途文言の更新（照合とフィンガープリントに言及）を入れた。有効化そのものは佐事の手作業（§6 の 1）。

### 7.3 質感シェーダ（paper）の Metal 移植

- 移植対象は **`paper`（和紙）＋共通プレリュード**。根拠：Expo 版の質感は背景専用シェーダ 4 種（`paper` / `grain` / `void` / `scan`、字には掛からない）で、`paper` はパレットファミリー 8 件中 3 件＋開発フィクスチャ曲に使われる最多の顔であり、プレリュードの全ヘルパ（`hash21` / `vnoise` / `fbm3` / 灯 / 枠 / 拍リフト）を使う上位集合でもある。出典は Expo 版 `src/textures/textureShader.ts`（プレリュード）と `src/textures/paper.ts`（本体）。
- 実装：`App/MusicageSpike/Glyph/TextureShaders.metal` に MSL で移植し、字形タブの Canvas で字の下に全面フィル（Expo 版の `TextureBackground` の位置）。SwiftUI の `colorEffect` ではなく描画フィルとして使う形で、uniform は `PaperTexture.swift` のドライバが供給する（pulse / low / energy は模擬拍から、lamp は `surfaceModel.ts` のフォロワ、focus は `IDLE_FOCUS`、drop は 0 固定＝このタブに認識ドロップは無い）。
- 数式の双子 `src/textures/surfaceModel.ts` も `MusicageCore/SurfaceModel.swift` に移植し、仕様の数値目標（中心 ≤42/255、四隅 ≤12/255、拍リフト ≤5/255 など）をスパイク側パレットでテストに固定した（平均 18〜22/255 の目標は Expo 側パレット地色前提のため未移植）。
- 移植時の取り決め：色は sRGB の素の数値のまま（線形化しない、Expo 側と同じ）、計算は float 精度（`hash21` は half では壊れる）、座標は pt のローカル座標（SkSL の fragCoord と同じ基準のつもり）。**実機で簀目の周期が 3 倍／1/3 倍に見えたら displayScale の掛け忘れ**なので、その時は `position` にスケールを掛ける。
- 未移植：`grain` / `void` / `scan`（material 関数の差し替えで足せる形にしてある）、灯の焦点を行の bounds に追随させる動き、認識ドロップの暗転（uniform は用意済みで 0 固定）。

### 7.4 計測の突き合わせ（Expo 側の値）

- Expo 側の測り方の正本は `src/typesetting/fontMeasure.ts` の `advanceMeasure`：コードポイントごとに `getGlyphWidths(getGlyphIDs(char))` の合計、ascent / descent は `getMetrics()`（Skia の符号）。フォントは `Skia.Font(typeface, sizePx)` の既定設定。
- 端末の外で同じ定義で測れたため、実機書き出しを待たずに値を用意した。Node 上で fontkit により同梱フォントの hmtx 送り幅と hhea メトリクスから算出し、CanvasKit（Skia WASM、`setLinearMetrics(true)` / hinting なし）で照合。結果は `Golden/measured-expo-2026-12-01.json`（`source.kind` は実機実測ではないため `expo-skia-estimate`）と差分表 `Golden/measure-diff-2026-12-01.txt`。
- **結果：8 ケース全てで Core Text 実機値と完全一致（送り幅・ascent・descent とも差 0）。** ascent / descent の出所も特定した：全 7 フォント共通で hhea ascent 1160 / descent -288（unitsPerEm 1000、OS/2 win も同値、typo は別値）で、Core Text も Skia も hhea を使う。
- 留保：CanvasKit を SkFont 既定設定（FreeType ヒンティング）で測ると比例幅だけ整数ピクセルに丸まる（最大差 0.88）。ただし react-native-skia の iOS 用 libskia.a には Core Text スケーラ（`SkScalerContext_Mac`）だけが含まれ FreeType スケーラが無いため、iOS 実機の Expo では丸めは起きないはず、というのが推定の根拠。
- 最終確定の手順（残件）：Expo リポジトリで作業ブランチ `feat/swift-measure-export` を切り、開発用画面から `advanceMeasure` と同梱フォントの typeface で 8 ケースを測って golden と同じ形式の JSON を共有シートで書き出し、`advance-golden.json` の `expected` と `source`（kind を `expo-skia` に）を差し替える。今回はブランチを作っていない（端末外で測れたため）。

## 8. 製品化（2026-12-01）

佐事の指示（「試作をやめて、MUSICAGE と同様の機能を仕上げてよ」）を受け、Expo 版フェーズ 2 相当との機能パリティまで引き上げた記録です。移植の正本は Expo 版コミット `63e4e68`。**この節の新規コードはコンパイル未検証**（この環境に Swift ツールチェーンが無いため、次の Codemagic ビルドで初めて確かめます）。MusicageCore の単体テストは追加済みですが、実行も未検証です（Codemagic の `swift test` ステップで回ります）。

### 8.1 画面構成

| タブ | 中身 |
| --- | --- |
| 舞台 | 製品のメイン。質感の地＋現在の歌詞行（または idle 時計／名板／plain 歌詞シート）＋帯域メーター＋caption |
| 耳 | 聴き取りの開始・停止と手動の「曲を当てる」、認識の段階と文言、拍（BPM・信頼度・小節・無音）と 3 帯域の状態 |
| 設定 | 曲の自動読み取り／質感（自動・なし・紙・粒子・闇・走査）／文字の大きさ／前後の行を表示。JSON で永続化 |
| 計測 | 開発用（従来の Core Text 計測）。「字形」タブは**字形ラボ**として、このタブの中から入る形に移した |

アプリの表示名は「MUSICAGE」に変更（バンドル ID `com.musicage.app.swift` は据え置き）。内部のターゲット名・型名（MusicageSpike 等）はそのまま。

### 8.2 移植したもの（MusicageCore）

- **拍エンジン**（`Beat/`）：`src/beat/beatEngine.ts` と `energyProfile.ts` を全量移植。20ms グリッド再サンプリング、オンセット、自己相関テンポ（60–180 BPM）、位相引き寄せ、小節頭推定、サージ検出（ガード条件含む）。合成クリックで 90/120/150 BPM にロックするテスト付き。
- **演出 direction**（`Direction/`）：`ruleBasedDirector`・パレット 8 ファミリー・サージ色・検証器を移植。seed は `"${artist}/${title}"` の FNV-1a で決定的。モーションも全量（入り 9 種・滞留 5 種・拍頭アンカー・ドロップ着地・reducedMotion）。舞台レイアウト（印刷領域・行組み・段下げ・折り返し）も `Stage/StageLayout.swift` に移植。
- **認識ループ**（`Recognition/`）：Expo の状態遷移を `RecognitionController` に再現。一発当てではなく、無音→有音エッジとアウトロ立ち上がりで自動再認識し、同曲は再錨のみ、エラー時は前の結果を保持。タイムアウト 20 秒、エラー文言は `recognitionCopy` と同一（`unavailable` のみ Swift 環境向けに文言変更）。
- **同期歌詞**（`Recognition/`＋`Sync/`）：LRCLIB の `/api/get`→`/api/search` フォールバック、長さ許容差 3 秒、LRU 64 件キャッシュ、LRC パース。再生位置は Expo と同じく「照合時のオフセット＋単調時計の経過」の錨方式で、補正は再認識時の再錨のみ。行切替は拍頭アンカー（80ms/250ms 窓・信頼度 ≥0.5）とアウトロ 15 秒・無音 4 秒の idle 復帰まで `lineScheduler` どおり。LRCLIB のクライアントヘッダは `MUSICAGE/0.1 (personal-use Swift client)` に変更（Expo 版は Expo client 表記だったため）。
- **質感 3 種**（アプリ側 `TextureShaders.metal`）：`grain` / `void` / `scan` を paper と同じ作りで Metal 移植。4 種すべてのドライバは `TextureBackground.swift` の `TextureDriver`（灯・焦点・色のフォロワと認識ドロップの暗転を含む）。
- **設定**（`Settings/`）：Expo の永続設定は `autoRecognize` の 1 項目だけだが、製品形の設定タブとして質感の固定・文字の大きさ・前後の行表示も同じ JSON（`Documents/musicage-settings.json`）に足した。Expo 形式のファイル（autoRecognize のみ）も読める。読み込み完了前に既定値 ON で自動照合を発火させないガードは Expo どおり。

### 8.3 舞台の配線（アプリ側）

`Stage/StageModel.swift` が耳→拍エンジン→認識コントローラ→50ms スケジューラ→direction／ドロップ／サージ／Watch を配線し、`Stage/StageRenderer.swift` が Canvas に描く。時計は最初から systemUptime 系で統一できるため、Expo の clockConverter は不要だった。Watch へは認識ドロップ時と行が変わるたびに `WatchNowPlaying`（曲名・アーティスト・**現在の歌詞行**）を送る（WATCH.md 参照）。

### 8.4 簡略化・未移植（正直な棚卸し）

- **plain 歌詞シート**：Expo の段組み・行折り返しの全組版（plainSheet）は移植せず、見出し＋本文＋注記の静的シートにした。
- **帯域メーター**：Expo の bandMeter（ピークティック等）は簡略化し、帯域エンベロープで駆動する 24 本のルールにした。
- **visualizer の pattern 選択**（波形などの可視化パターン切替）は今回の 7 項目に含まれないため未移植。
- **idle 時計の字の滞留モーション**（breathe の位相波）は付けず静止表示。ドロップ時の散り退場は実装済み。
- **フェーズ 3（Claude API ディレクター）**は Expo 版にも無いため対象外。
- 認識ドロップで最初の行を拍頭に着地させる処理は実装したが、ドロップ直後の行スケジュールとの兼ね合いは実機で要確認。

### 8.5 次の確認

1. Codemagic ビルド（`swift test` の結果含む）。
2. 実機：舞台の行送りが拍に乗るか、paper 以外の質感の粒度、認識の継続動作（曲終わり→再認識）、Watch に現在の行が出るか、設定の永続化。
3. G1 判定（Swift 版を本線にするか）は佐事の判断待ち。

### 8.6 ビルド3（製品化ビルド）成功（2026-12-02）

- Codemagic ビルド #9（コミット ec3b92a）が成功し、アプリのビルド番号 3 として App Store Connect へアップロード済み（IPA 19.04 MB）。内部グループ「内部」の自動配信で TestFlight に届く。
- パッケージ単体テストは 128 件すべて合格（MusicageCore 119 / MusicageTypeset 4 / MusicageEar 5）。
- #4〜#8 の失敗と修正：LrclibClient の三項演算子・`return .ケース` の空白落ち（16件→修正）、lyricsRank 条件の書き換え、BeatEngine の static 呼び出し修飾、StageModel の文字列補間、normalizeName の括弧正規表現の移植漏れ（Expo 原典どおりに修正）、StageRenderer の @MainActor 化。
- 残るは §8.5 の実機確認と G1 判定。

### 8.7 シェル合わせ込み（2026-12-02）

実機に入れた佐事から「Expo 版と UI が違いすぎる」との指摘を受け、舞台の中身（組版・質感・拍）はそのままに、画面のシェルを Expo 版（src/app/MusicageApp.tsx、正本コミット 63e4e68）に合わせた。

- タブバーを撤廃。ルートは舞台（StageView）1 画面のみ。耳・設定・計測はタブから外した。
- ワードマーク行を追加：左に「MUSICAGE」（12pt・字間5・ink 85%）、右に状態ドット（6px・10px 枠、聴き取り中は塗り、照合中はリング）＋状態ラベル（10pt・字間2.5、「LISTENING」「MATCHING」「LYRICS」「IDLE」「MIC OFF」「MIC ERROR」）。横パディング 24、上 12。色はその曲のパレット（chromeTheme の流儀：inkMuted は ink と背景の 0.45 混合、border は 0.65 混合、surface は背景と ink の 0.06 混合、scrim は背景 60%、pressed は accent 18%）。
- 下部コントロールスタックを追加（左寄せ・間隔 16・下パディング 18・横パディング 24）：「曲を読み取る」ボタン（照合中は「聴き取り中…」でキャンセル、歌詞取得中は無効）＋「設定」ボタン＋マイク開始／停止ボタン。ボタンは Expo の ChromeButton どおり（最小高 48・横パディング 18・角 14・1pt の罫、主ボタンは accent の罫、12pt 太字・字間 1.5・ink 90%、無効時は 40%）。設定はシートで開く（Expo の SettingsSheet どおり：見出し 15pt・字間 2、自動読み取り行と説明、閉じるボタン）。Swift 版だけの質感・文字サイズ・前後の行の各設定はシート内に残した。
- 空の舞台をタップすると下部コントロールがフェードで隠れる／出る（Expo の immersive-toggle どおり）。タップ判定は舞台レイヤー（Canvas 側）に置き、ボタンへのタップとは別レイヤーにした。
- 計測タブを撤廃。字形ラボ／計測は設定シート内の「開発用」ブロックの「計測」行から開く（MeasureSpikeView の内側の NavigationStack は外し、シートのスタックを使う）。
- Watch の配線は変更なし（PhoneWatchBridge の activate はアプリ起動時、StageModel.start() は舞台の onAppear のまま）。

残る差分（未移植・意図的なもの）：
- Expo の FixtureControl（開発用フィクスチャ曲の再生）は Swift 側にフィクスチャ再生の仕組みが無いので未移植。
- Expo の設定シート下部の patternReading（音の見え方の選択の開発用表示）は Swift 側に visualizer pattern の仕組みが無いので、代わりに「計測」への入口を置いた。
- Expo のマイク状態「requesting」（許可を求めている間）は Swift 側に該当する状態が無く、ボタン無効化もしていない。
- Toggle の見た目（thumb の色など）は SwiftUI の既定に寄せており、Expo の Switch と完全一致ではない。
- 細かい見た目（シートの高さ、フェードの速さ、タップの当たり判定）は実機確認待ち。

### 8.8 実機フィードバック対応（ビルド4、2026-12-02夜）

ビルド4の実機報告（「トップ画面に日付がない」「ビジュアライザがない」「読み取りは成功しない」）への対応ラウンド。いずれもコンパイル未検証（この VM に Swift/Xcode が無い。初回確認は Codemagic のビルドと `swift test`）。

#### 認識（ShazamKit 照合）

経路を端から端まで実コードで追った。耳（EarListener／EarMatcher）は Expo ネイティブモジュールの忠実な移植で、音声セッション・タップ・matchStreamingBuffer 供給・20秒タイムアウト・エラー写像に移植漏れは見つからなかった。手動ボタン→StageModel.recognize()→RecognitionController→startMatchHandler の配線、自動認識トリガ（無音→有音・outro の各エッジ）も原典どおり。

コード上で確認できた唯一の欠陥は **ShazamKit のエンタイトルメントがアプリに無い**こと。カタログ照合には App ID 側の App Service（2026-12-01 に有効化済み）に加えてアプリ側の `com.apple.developer.shazamkit` が要る、というのが Xcode の Capability が書く内容であり、project.yml には逆に「エンタイトルメントは不要」と誤ったコメントがあった。`App/MusicageSpike/MusicageSpike.entitlements` を新設し、project.yml の対象に配線した（コメントも訂正）。

あわせて、失敗の切り分け用に診断を配線した：SHSession の実エラー（ドメインとコード、例 `com.apple.ShazamKit 202`）・タイムアウト・エンジン停止を EarListener の `onMatchDiagnostic` から StageModel.matchDiagnostic へ流し、Chrome のメッセージ下（10pt の小行）と設定シート開発用ブロックに表示する。利用者向け文言は Expo のコピーのまま変えていない。

**ただし同夜の追加証拠で見立ては変わった。** 22:40、佐事から「Apple Watch の方、いつの間にか曲が読み取れてた」と報告があった。Watch は表示専用で、WatchNowPlaying（matched）を送れるのは Swift 版 iPhone アプリだけなので、照合→RecognitionController→StageModel のドロップ分岐（Watch 送信と direction 設定は同じ handleResultChange 内）は少なくとも一度は完走している。つまり「照合の全面失敗」ではない。舞台側には Watch 送信に無い表示ゲートがある：未同期の名板は `roomQuiet` でない間だけ（無音が約4秒続くと待機画面へ戻る）、同期行はスケジュールの位置が範囲内のときだけ、待機画面で曲名が出るのはグリフ描画のキャプション行だけ。曲が終わった／止めた後に iPhone を見ると「成功していない」ように見え、Watch は最後の状態を保持する既知の癖で成功が残って見える、という筋が全証拠と矛盾しない。エンタイトルメント追加は仕様上の正しさとして残すが、「これが原因だった」とは断定しない。次回実機では、手動読み取りが失敗した直後に Chrome 下の診断行（エラーコード）を読むことで、セッション拒否（102/202 系）か未発見かを切り分けられる。

（2026-12-06 追記：このキーは BRIEF11 で外した。再発行したプロファイルに載らず、ビルド11のアーカイブが署名で止まったため。許可は App ID 側の App Service で得る。§8.9 の Watch 側も同じ。経緯は WATCH.md の 2026-12-06 の変更。）

#### 待機画面の時計・日付

buildClockIfNeeded／drawIdle は Expo の composeClock の忠実な移植で、座標・色・フォントキー・printArea の計算に静的な誤りは特定できなかった。そこで描画パイプライン自体を実フォントで固定するテストを追加した（MusicageTypeset の GlyphOutlineTests：同梱 TTF を読み、数字・コロン・日付文字のグリフ番号とパスが空でないこと、実寸（26px）でもパスが残ること、上下反転の向きを検証。期待値は実 TTF を実測して決めた）。あわせて StageRenderer が描画のたびに「時計グリフ数／フォント代替の有無」を clockDiagnostic に記録し、設定シート開発用ブロックで読めるようにした。次回実機で「グリフ0字（＝構築側）」「代替あり（＝フォント解決）」「字数正常なのに見えない（＝描画・色側）」を切り分けられる。なお Expo 原典にある「日付ベースラインをメーターの余地で抑えるクランプ」は Swift 移植で落ちていたが、通常の画面比では日付行は印刷領域内に収まるため今回の症状の原因ではない（未復元）。

#### ビジュアライザ

Expo の src/visualizer と bandMeter.ts を MusicageCore へ移植した（Visualizer/ に7ファイル：EarLevel、Discipline、Patterns、SelectPattern、PatternStore、BandMeter、PatternReading。単体テスト4ファイル、期待値は Expo の __tests__ が正本）。fnv1a は JS（UTF-16 単位）と Swift 既存実装が一致することを確認した。

アプリへの組み込み：StageModel が曲の確定時に PatternBook（Documents の musicage-patterns.json、設定ファイルの隣）を引き、記憶が無ければ PatternObserver が拍のサンプルで曲を聞いて選び、結果をブックに覚える。StageRenderer は従来の簡易メーターを廃し、planStageVisualizer に従って全舞台（時計＝bars、名板＝曲のパターン、シート＝bars-bold、同期＝曲のパターン）にフルメーター（帯域フォロワー、bars-bold のピークティックとキックのアクセント点灯、パターン切替の 1200ms クロスフェード）を描く。設定シート開発用ブロックに patternReading の行も復活した。

簡略化・未移植（正直な記録）：
- ~~描画できるパターンは bars／bars-bold のみ。~~ BRIEF13（Expo 15b：da8a87c・b537212・35e31dd・2b9a2cb）で、wave・ripple・ring・立涌（tatewaku、curtain の代替。curtain はキーごと廃止、規則 v3）・landscape（稜線と岩まで）を移した。描画の中身は MusicageCore の `PatternScene.swift`（曲ごとの状態 PatternRunner と、描く図形の一覧）で、StageRenderer はそれを Canvas に描くだけ。~~stipple は Expo でも未実装なので bars に落ちる（名板では bars-bold）。~~ stipple は BRIEF25（Expo c6539cd）で描画を入れ、同時に選択規則の偏り修正（速い×安定→landscape／ring、最終行から bars を外す、観測できなかった曲は最終行から選んで覚えない）を移した（規則 v5、`.work-notes/REPORT25.md`）。背面パターンの 0.6 倍と行の切り抜き（決定6：縁ぼかし E3＋「閉じて開く」M3）、間奏・空行で曲のパターンを残す規則（決定5、`StageSourceKind.interlude`）、名板の存在感（帯 56px・濃く・太く）も入れた。15d の連動（surge の reach・キメ）は入れていない。詳細は `.work-notes/REPORT13.md`。
- メーターの帯域フォロワーは両バリアントで共有（Expo は BandMeter のマウントごと）。入力は StageModel の平滑済みエンベロープ（Expo は拍の共有値）。BRIEF13 以降、メーターの状態も曲ごとの PatternRunner に入った（曲が替わると初期化）。
- PatternBook は同期読み込みに変更（TS は Promise）。読み込み直後の LRU 順序は不定、保存はキーソートで決定的にした（パースは順序非依存なのでファイル互換は保たれる）。

#### 次の確認

1. Codemagic ビルド（新規テスト含む `swift test` の結果）。
2. 実機：手動読み取りの成否（失敗時は診断行のコード）、待機画面の時刻＋日付、設定シート開発用の時計診断、各舞台のビジュアライザの動き。

### 8.9 Watch 単体スパイク（2026-12-02夜）

§8.8 のビルドを出す前に、本人から根本の指摘があった：「Apple Watch で完結できない？ 2つのアプリを立ち上げるくらいなら iPhone で Expo 版を立ち上げて終わり」。現行の Watch は表示専用（耳は iPhone）で、その分担のままでは Swift 版の存在理由が細る。そこで Watch 単体スパイクを先に実装し、§8.8 の修正分と合わせて1回のビルドで出す方針にした。成功基準は「iPhone アプリを開かずに、腕のマイクで曲を読み取り、曲名と歌詞の現在行を腕に表示する」一連が実機で通ること。通らなければ Swift 版ごと畳む判断材料になる。

#### 実装

- **単体の耳**（`Watch/WatchStandaloneEar.swift`）：SHManagedSession（watchOS 10+）が録音・署名生成・照合を担う。`results` の連続モードで聞き取り、一時的な `.noMatch` は聞き取り継続（iPhone 側が nil エラーの didNotFind を継続扱いするのと同じ）、20秒で `cancel()` して打ち切り（iPhone 側の照合タイムアウトと同値）。当たった media item は EarListener と同じ読み方（shazamID／title／artist／predictedCurrentMatchOffset、無効なら matchOffset）で取り出す。失敗時は ShazamKit のドメイン／コードを診断として保持し、画面の小行に出す（§8.8 の iPhone 側診断と同じ流儀）。
- **歌詞と現在行**：MusicageCore の LrclibClient で Watch の通信から直接引く（キャッシュなし）。`resolveLyrics` で LyricResult にし、同期歌詞があれば照合オフセットを LyricAnchor にして歌詞時計で位置を進め、250ms ごとに現在行＋次行を更新する。行の選択は Core に追加した `lyricWindow`（`Sync/LyricWindow.swift`、単体テスト7件）：activeLyricIndex の上に「空テキスト行（間奏）は読み飛ばし、現在行は直前の歌唱行、次行は次の歌唱行」という小画面向け規則を載せた。プレーン歌詞は先頭2行の静止表示（`plainLyricWindow`）。
- **Core の watchOS 対応**：MusicageCore は全ソースが Foundation のみ import だったため、Package.swift に `.watchOS(.v10)` を足し、Watch ターゲットがパッケージをリンクする形にした（専用の最小クライアントは作らない。理由：LRCLIB の検索・正規化・行パースは検証済みの資産で、二重実装は突き合わせコストの方が高い）。
- **エンタイトルメントと Info.plist**：Watch ターゲットにも `Watch/MusicageWatch.entitlements`（`com.apple.developer.shazamkit`）を用意し project.yml に配線。マイク用途説明文（iPhone と同じ文言）も Watch 側に設定した。SHManagedSession はマイク許可を自ら求め、その際にこの文言を使う（WWDC23 セッション 10051 の説明どおり）。Watch の deployment target は既に 10.0 で、引き上げは不要だった。
- **UI**：既存の名板レイアウトを土台に、単体が動作中／結果保持中は単体側を優先表示（状態・曲名／アーティスト・現在行＋次行・診断小行）し、単体が待機のときは従来の iPhone フィード（歌詞行／曲名／3バンドメーター）がフォールバックで残る。PhoneWatchBridge 経路は無変更。「腕で読み取る」開始ボタン、「止める」、「閉じる」（結果を捨てて iPhone 表示へ）を追加。ボタン追加で小さい Watch では収まらないため、内容は ScrollView にした。

#### API の裏取り（ドキュメントで確認できた範囲）

- SHManagedSession：watchOS 10.0+、`init()` は Shazam カタログ用、`prepare() async`、`result() async` と `results` AsyncSequence、`cancel()` で録音停止とシーケンス終了（Apple のクラスリファレンスと WWDC23 10051 で確認）。
- 照合結果の読み方（predictedCurrentMatchOffset 等）は、このリポジトリでコンパイル実績のある iPhone 側 EarListener のコードが正本。
- 確認できていない前提：`results` の要素型の細部（`.error` の関連値が SHError であること）と、SHError を NSError にブリッジしたときのドメイン表記。診断表示は `(error as NSError).domain/.code` を使うため、表記が想定と違っても表示が崩れるだけで照合フローには影響しない。初回ビルドと実機で確認する。

#### 割り切り・既知の制約

- 前面で開いている間だけ聞き取れる。手首を下ろしてサスペンドされれば照合は止まり、最後の状態が保持表示される（従来の癖と同じ）。
- 単体モードに帯域メーターは無い（SHManagedSession は特徴量を公開しない）。メーターは iPhone フィード側のみ。
- 単体の結果は永続化しない。Watch アプリが終了すれば消え、次回は iPhone フィードから始まる。
- Watch 側 App ID（`com.musicage.app.swift.watchkitapp`）の ShazamKit App Service 有効化は本体がブラウザで別途実施。有効化でプロファイルが無効化される場合は、iPhone 側（§8.8）のときと同様に Codemagic 側で同じ参照名のまま再取得が要る可能性がある。

#### 次の確認

1. Codemagic ビルド（§8.8 と本節をまとめて。`swift test` に LyricWindowTests 7件が加わる）。
2. 実機：iPhone アプリを開かずに Watch だけで「腕で読み取る」→照合→曲名＋現在行が出るか。マイク許可ダイアログの出方（文言つきで出るか）。歌詞が腕の通信（iPhone 経由／Wi-Fi）で取れるか。曲の途中から読み取った場合に現在行が合うか。失敗時は診断小行のコードを控える。

### 8.10 歌詞送りの停止対応・読み取りボタンの廃止・Expo 版との棚卸し（2026-12-03）

実機報告「Watch 単体で読み取りは完走するが、途中から歌詞の行送りが止まる」と、佐事の設計指示「アプリを起動している時点でマイク読み取りが前提。読み取りボタンは無くし、未読み取りなら自動で読み取る」への対応。あわせて Expo 版との機能差を表にした。この節の変更はどれもコンパイル未検証（この VM に Swift/Xcode が無い）。

#### 歌詞送りが止まる件

コードから特定できた原因は2つで、どちらも直した。実機での再現確認はまだなので、「これで直った」とは言い切れない。

1. **時計が端末のスリープ中に止まっていた。** 位置は「アンカー＋経過時間」で計算していたが、経過時間の元が `ProcessInfo.systemUptime`（mach_absolute_time）で、これは端末がスリープしている間は進まない。Watch は手首を下ろすたびにスリープするので、そのたびに位置が実際の曲より遅れ、遅れは積み上がる一方だった。見た目には、行送りがだんだん遅れて止まったように見える。
2. **最初の照合のあと、位置を直す機会が一度も無かった。** 単体の耳は1回当たると SHManagedSession を止めていたので、1 の遅れも、最初のオフセットのずれも、そのまま残った。

直した内容：

- 時計を `MonotonicClock`（Core、mach_continuous_time。スリープ中も進む）に統一した。アンカー、スケジューラの現在時刻、照合時刻、耳のフレーム時刻（EarListener がタップ内で絶対時計から移し替える）がすべて同じ基準になる。iPhone 側（StageModel、EarListener）も同じ時計に揃えた。
- Watch は位置をタイマーで進めない。画面を描くたびに（TimelineView、0.25 秒刻み）アンカーと時計から現在行を計算するので、描かれなかった時間が何秒あっても、次に描いた時に正しい行へ跳ぶ。
- Watch のセッションは最初の照合で止めず、連続モードのまま聞き続ける。後続の照合結果は `LyricFollower` の規則に通す：同じ曲で推定位置との差が 1,000ms 以上なら再アンカー（前にも後ろにも）、それ未満は無視、別の曲なら曲ごと差し替えて歌詞を引き直す。曲・行・アンカーをまとめて持つ `LyricFollowSession` を Core に足した。
- iPhone 側はもともとタイマーの累積ではなく、50ms ごとにアンカーと時計から位置を計算していた。変えたのは時計の基準だけ。

特定できていないこと：SHManagedSession が連続モードで、同じ曲に対してどのくらいの間隔で照合結果を返すか（返さなければ再アンカーは起きない）。手首を下ろしている間の TimelineView の更新頻度。どちらも実機でしか分からない。

#### 読み取りボタンの廃止

- **iPhone**：「曲を読み取る」ボタンと「マイクを止める」ボタンを撤去した。舞台を開くとマイクが始まり、アプリが前面に戻るたびにも始め直す（聞き取り中なら何もしない）。未確定（結果が無い、曲がアウトロを過ぎた、前回の試行が失敗した）で音が鳴っている間は、5 秒おいて自動で読み直す（`AutoRecognitionTrigger` の `retryUnconfirmedAfterMs`。指定しなければ Expo の規則のまま）。状態は「聴き取り中…」「歌詞を探しています…」の行で出し、失敗の文言と診断行は次の照合が当たるまで残す。マイクが拒否された／始められなかった時だけ「マイクをもう一度試す」ボタンが出る。
- **設定**：「曲の自動読み取り」のスイッチを外した。ボタンが無いので、切るとアプリが何もしなくなるだけだった。保存済みの `autoRecognize` はファイルに残し、読まない。
- **Watch**：「腕で読み取る」「止める」「閉じる」を撤去した。アプリが前面にある間は聞き取り、当たらずに 20 秒たつか失敗すると、5 秒おいて聞き直す（`autoListenWaitMs`）。バックグラウンドへ行くとセッションを閉じ、持っている曲は時計で追い続ける。戻るとセッションを開き直し、最初の照合で再アンカーする。腕が曲を持っていない間は、iPhone から届いた曲名・歌詞行・メーターを状態表示の下に出す。

#### Expo 版との棚卸し

**2026-12-03 にやり直した。** 最初の表は Expo リポジトリを読めないまま仕様メモから作ったもので、下の表はそれを捨て、Expo の実ソース（`~/workspace/projects/musicage` の `src/` 全体と `modules/expo-musicage-ear`。作業ツリーは `feat/auto-follow-sync`）と Swift の実コードを突き合わせて作り直したもの。Expo 側は読んだだけで変えていない。この節の Swift の変更はどれもコンパイル未検証。

##### `feat/auto-follow-sync` の状態

- ブランチはある。ただし**コミットが1つも無い**。2026-12-02 に `feat/stage-patterns` の先頭（63e4e68）から切っただけで、中身（設計書 §10 と実装 25 ファイル、同日 22:41〜22:50 の更新）は**作業ツリーに未コミットのまま**置かれている。`master`（c2e33bb）にはマージされていない。この VM では git を実行できなかったので、ブランチの位置は `.git` の参照と reflog を読んで確かめた（`git status` による差分の確認はしていない）。
- 中身は3つ。①自動追従（`songFollow.ts`・`songShift.ts`、`lineScheduler.ts` の `LAST_LINE_TAIL_MS`）。②操作層を普段は描かない（`useTransientControls.ts`、マイク停止ボタンの廃止）。③途中からの同期は、もともと入っていた仕組みの確認とテストの追加、それに「再同期」ボタン。
- Swift への輸入：①と②は輸入した。③は、Swift の耳がすでに `predictedCurrentMatchOffset` を読み「照合位置＋経過時間」で位置を出しているので、足す物が無かった（期待値のテストだけ移した）。「再同期」ボタンは輸入していない。Swift は読み取りボタンを持たない設計で、推測の聞き直しが同じ曲を返せば時計が取り直される（Expo と同じ）。
- Swift の再アンカー規則（`LyricFollower`、差が 1,000ms 以上で取り直す）は Watch 単体の連続セッション専用で、iPhone は Expo と同じく照合のたびにアンカーを置き直す。重複も競合もしない。

##### 棚卸し表

| 機能（Expo のファイル） | Swift 側の状態 | 差・簡略化の内容 |
| --- | --- | --- |
| 耳モジュール（`modules/expo-musicage-ear`） | 移植済み | 解析（EarAnalyzer）は同一。エンジン・タップ・割り込み・照合も同じ。変えたのは時計（スリープ中も進む時計）と、イベントでなくコールバックで返す点。`clockConverter`（JS 時計への変換）は時計が1本なので無い |
| 耳の状態（`useNativeEar.ts`） | 部分移植 | `requesting` を今回輸入（下記）。バックグラウンドで止めて前面で再開するのも今回輸入。割り込み（通話など）は Expo が文言を出して止まるのに対し、Swift は文言を出さず自動復帰に任せる。復帰しなかった時に聴いていない状態が表示に出ない |
| Expo Go 用のメーター耳（`useMicrophoneAnalysis.ts` ほか） | 対象外 | ネイティブの耳が無い環境の代用で、Swift には要らない |
| 認識の状態機械（`useEarRecognition.ts`） | 移植済み | `unavailable` の状態は Swift では起きない。照合開始の失敗が試行と結び付いていない（古い失敗が新しい試行を終わらせうる） |
| LRCLIB、LRC、歌詞キャッシュ、resolveLyrics | 移植済み | 細部の差：曲名に `+` があると URL の符号化が違う（推定、未実行）。JSON の型検査が Swift の方が緩い。BOM や特殊な改行の扱いが違う。曲の長さは Swift では渡っていない（Expo のネイティブ側も送っていない） |
| 自動再認識（`autoRecognition.ts`） | 移植済み | 未確定時の 5 秒リトライは Swift 独自（読み取りボタンの代わり） |
| 自動追従（`songFollow.ts`・`songShift.ts`） | 移植済み（今回） | 上のリトライを「確かな合図」の1つとして足してある。推測で始めた照合が外れても、その曲は確定のまま扱う。45秒の巡回（Expo acc7be9）は 2026-12-06 に iPhone 側へ輸入（BRIEF12）。Watch 単体は連続モードの SHManagedSession が聞き続けるので巡回なし |
| 歌詞時計、行スケジューラ | 移植済み | `LAST_LINE_TAIL_MS`・`isPastLastLine` を今回輸入 |
| 操作層（`useTransientControls.ts`、`MusicageApp.tsx`） | 移植済み（今回） | 普段は隠し、タップで出し、最後に触ってから 5 秒で消える。出入り 0.18 秒／0.32 秒。主ボタン（読み取る／再同期）は Swift には無い |
| 設定（`settingsStore.ts`、`SettingsSheet.tsx`） | 部分移植 | 「曲の自動読み取り」の行は外したまま（本人の判断待ち）。保存済みの値は読まれない。質感・文字の大きさ・前後の行は Swift 独自。開発用の欄が製品ビルドにも出る |
| 拍エンジン、エネルギー（サージ） | 移植済み | 同一 |
| 演出ルール、パレット | 移植済み | 同一。合成文字や異体字セレクタを含む行でだけ判定が変わりうる |
| `validateDirection` | 部分移植 | 型のある値の検査だけ。JSON など外から来た値の検査は無い（今は使う場面が無い） |
| モーション（`motion.ts`） | 移植済み | 同一 |
| サージの色（`surgeColors.ts`） | 移植済み（第5弾） | 混ぜ方を reanimated の `interpolateColor` と同じガンマ 2.2・チャンネルごとの丸めに直した（Core `interpolateColorGamma`）。字の濃淡グラデーション（`inkBody`・`accentBody`）も Core に移した。灯りの色（`lightHexFor`）と操作層の色は Expo でも sRGB の `mixHex` なので、そのまま |
| 字の描画（`GlyphLayer.tsx`） | 移植済み（第5弾） | 濃淡グラデーション（現在行・退場行・待機時計とその散り・名板と歌詞シートの曲名。コンテキスト行・アーティスト行・キャプションはベタのまま、Expo と同じ）、アクセント行の強調字の色と行の進みに沿った移り、太い書体の縁取り、回転と拡大の支点（ベースライン原点）を Expo に合わせた。差：縁取りの幅 0 の細線は Skia の hairline を 1 デバイスピクセルで真似ている。待機時計の散りで字の重みと曜日の色を持ち越すようにした。字の順番の数え方（空白を数えない）と先行時間のクランプは §8.10 で合わせ済み |
| 拍頭グロー（`GlowLayer.tsx`） | 移植済み（第5弾） | 字と同じモーション（入り・拍の膨らみ・回転）に付いていき、不透明度は字の不透明度×グローの強さ。字ごとにぼかしの層を持つ（最大3）。差：Skia の `Blur` の値と SwiftUI の `.blur(radius:)` の見え方が同じかは未確認 |
| レイアウト（`layout.ts`） | 移植済み | 装飾ぶんの領域の差し引き（`lineArea`）を今回輸入。フォントが欠けた時は代替フォントで描く（Expo は描かない） |
| 装飾（`Ornaments.tsx`） | 移植済み（今回） | rule・二重の frame・circle・grid・numeral を Expo の寸法と色で描く。ルール版が出すのは frame・circle・rule |
| コンテキスト行（`LyricStage.tsx` の `contextLine`） | 移植済み（今回） | 縦書きの主行の左右に置く配置、10×2 のアクセント罫、fade の入り、印刷領域へのクランプ |
| 現在行の接地シャドウ | 移植済み | 同一 |
| 待機時計（`idleComposition.ts`） | 移植済み（今回） | 組みは Core の `composeClock`。日付ベースラインのクランプ（メーターの上）と時刻のクランプ（印刷領域の上端）を含む。入りは rise、影は時計全体に1つ、キャプションは 0.6 とアクセント罫。**呼吸アニメーションは Expo にも無かった**（下記）。未移植：ドロップ後にキャプションが1字ずつ出る動き。散る時計の字は色と濃さの区別をしない |
| 名板（`nameplate.ts`） | 移植済み（今回） | 組みは Core の `composeNameplate`、描画は Canvas。曲名は舞台の行として入る（rise、または認識直後は drop）。曲名のグローは第5弾で同じ仕組みに通した。ただし曲名は強調字を持たない（`emphasis: []`）ので、Expo でも Swift でも実際には光らない |
| plain 歌詞シート（`plainSheet.ts`・`PlainBody.tsx`） | 移植済み（今回） | 組みは Core の `composePlainSheet`、描画は Canvas。本文は 1.5 秒待って 1.2 秒で現れる。ランプは本文に当たる。未移植：曲が替わる時に本文が 0.4 秒で消える動き（すぐ消える） |
| 質感シェーダ4種、表面モデル | 移植済み | 同一。差：パルスと時刻の出どころ（Swift は連続のパルスと絶対時計、Expo は段階のパルスとフレーム差の累積） |
| ビジュアライザの選択・記憶 | 移植済み | 同一。差：記憶の新しい順が保存で失われる |
| 帯域メーター（`BandMeter.tsx`） | 移植済み | reduced motion で止める処理（フォロワ 0、ピークなし、フラッシュなし、切り替えは即時）を今回輸入。色をサージ込みのインクに今回合わせた。差：舞台が替わってもフォロワを持ち越し、クロスフェードする（Expo は舞台ごとに作り直す） |
| 焼き付き回避ドリフト | 部分移植 | 半径と周期は同じ。動き方が違う（Swift は時計の正弦、Expo は 0 から始まる区間のイージング）。質感の地は動かさない |
| 画面点灯維持 | 移植済み | 耳が動き出してから点け、止まった時と失敗した時に解除する |
| 操作のボタン、配色（`ChromeButton.tsx`、`chrome.ts`） | 移植済み | 見た目は同一。アクセシビリティのラベル指定は無い |
| FixtureControl（`dev/fixture/*`） | 対象外 | 開発ビルド（`__DEV__`）でだけ出る、架空の曲を流す仕掛け。ShazamKit の無い Expo Go で舞台を動かすための物で、Swift は実機で耳が動くので要らない |

##### 前の表から変わった所

- 「待機時計の呼吸アニメーション」は残り物ではなかった。Expo の時計は rise で入って止まり、呼吸はしない（`breathe` は昔の待機ポスター用で、今は何も使っていない）。メモの読み違い。
- 「`feat/auto-follow-sync` は未確認」→ 上のとおり確認し、輸入した。
- 「タップで操作群を隠す：手動のみ」→ Expo は自動で消える。輸入した。
- 「装飾：Swift 独自の寸法、grid／numeral は描かない」→ Expo の寸法で5種とも描く。frame は角丸の1本線ではなく二重の角罫で、色はアクセントではなくインク。rule は行の上ではなく下（縦書きは右）。
- 「コンテキスト行：前行の右寄せと印刷領域へのクランプ」は Swift の代用だった。Expo の配置（主行の右端・左端に揃える、縦書きは左右に置く）に置き換え、代用の `contextLineShift` は消した。
- 「拍エンジン、サージ色、モーション：移植済み」のうち、サージ色は混ぜ方が違う。字の描画（グラデーション、アクセントの色、縁取り）は表に無かった未移植。
- 「帯域メーター：reduced motion でも止まらない」→ 止めた。
- 「ランプの焦点：歌詞シートでは待機位置」→ 本文に当てた。
- 「FixtureControl：未移植」→ 対象外と判断した（理由は表）。

##### 今回の輸入

- Core：`Recognition/SongFollow.swift`・`SongShift.swift`、`Sync/LineScheduler.swift`（追記）、`Stage/TransientControls.swift`・`IdleComposition.swift`・`Nameplate.swift`・`PlainSheet.swift`・`Ornaments.swift`・`ContextLine.swift`、`Stage/StageDisplay.swift`（キャプションの定数）。
- アプリ：`StageRenderer.swift`（時計・名板・歌詞シート・装飾・コンテキスト行・メーター）、`StageModel.swift`（追従、`requesting`、バックグラウンド停止）、`StageView.swift`（操作層、SwiftUI 版の名板と歌詞シートの撤去）、`StageChrome.swift`、`StageSceneBuilder.swift`。
- `requesting`：耳を始めてから最初のフレームが届くまで。その間は状態が `IDLE`、画面点灯維持なし、ShazamKit に聞かない。Expo は開始の完了で切り替えるが、Swift は最初のフレームで切り替える。
- テスト（Expo の `__tests__` の期待値）：`SongFollowTests.swift`（SongShift・SongFollow・AutoRecognitionExpo・TransientControls）、`LineSchedulerTailTests.swift`、`IdleCompositionTests.swift`、`NameplateTests.swift`、`PlainSheetTests.swift`、`OrnamentContextTests.swift`（`LyricStage.test.tsx` の装飾とコンテキスト行の節）。

#### 次の確認

1. Codemagic ビルドと `swift test`。この節のコードは一度もコンパイルされていない。
2. 実機（iPhone）：曲が替わった時に自分で読み直すか。操作がタップで出て 5 秒で消えるか。時計・名板・歌詞シートの組みが Expo 版と同じに見えるか。歌詞シートの本文の描画が重くないか。
3. 実機（iPhone）：通話などの割り込みのあと、聴き取りが戻るか。バックグラウンドから戻った時に読み直すか。
4. 実機（Watch）：§8.10 の前半（歌詞送り）の確認はまだ残っている。
