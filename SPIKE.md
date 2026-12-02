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
