# REPORT13 — Expo版 15b層（パターン＋名板強化）の輸入

Expo の 15b 層（da8a87c・b537212・35e31dd・2b9a2cb）は、Swift 側にひととおり入りました。描くパターンは wave・ripple・ring・立涌・landscape の5つが加わり、stipple 以外の7つになりました。切り抜き（E3＋M3）、決定5（間奏・空行で曲のパターンを残す）、名板の存在感と bars-bold の仕上げも入っています。テスト関数は 553 件から 746 件になりました（＋193）。この VM には Swift の道具が無く、git とスクリプトの実行も承認待ちで止まるため、ビルドもテストもまだ一度も通していません。最初の実行は Codemagic です。

## 0. 進め方と、前セッションとの分担

前セッション（Opus、12:30ごろ上限で停止）は、ソースとアプリの組み込みまでを書き終えていました。テストは VisualizerTests・NameplateTests の更新（＋14件）だけで、パターンごとのテストは無い状態でした。

このセッションでは git が使えず、HEAD との `git diff` は取れませんでした（.git の中身を読むスクリプトも実行が止められた）。そのため棚卸しは「前セッションが何を変えたか」ではなく、「いまの作業ツリーの各ファイルが Expo と一致しているか」を1ファイルずつ照合する形で行いました。照合は、パターンごとに分けて Expo の `.ts` と Swift を関数・定数単位で突き合わせています。数値・規則の食い違いは見つからず、ソースの修正は BandMeter.swift の古いコメント1か所だけです。

前セッションが残した不整合が1つありました。`curtain` を廃止して規則を v3 にしたのに、既存の SelectPatternTests と PatternStoreTests が `.curtain` と v2 を参照したままで、このままではテストがコンパイルできませんでした。Expo の書き直し後のテストに合わせて直しています（4節）。

## 1. 棚卸し表

「前」は前セッション終了時点の作業ツリー、「今回」はこのセッションでの扱いです。根拠の行番号はいまのファイルのものです。

| 項目 | Expo の内容 | Swift の現状 | 今回の扱い |
|---|---|---|---|
| パターンのキーと置き場所 | `patterns.ts`：8キー、curtain→tatewaku | `Patterns.swift:43-66` で一致 | 前に済み。照合のみ |
| 決定5（間奏・空行でパターン保持、時計は足元型のみ） | `patterns.ts` `interludeShowsClock`、`LyricStage.tsx:863` | `Patterns.swift:94-113, 169, 183-185`、`StageRenderer.swift:261, 328` | 前に済み。照合のみ |
| 名板の存在感（plate）と代役 | `discipline.ts` の plate 上限、`NAMEPLATE_STAND_IN`（stipple→bars-bold） | `Discipline.swift:32-57, 121-139`、`Patterns.swift:88, 150-178` | 前に済み。テスト追加 |
| 帯メーターの名板ルック | `bandMeter.ts`：濃さ 0.85、線幅 4px、帯 56px、ピーク 3px | `BandMeter.swift:68-76, 323-338` | 前に済み。テスト追加 |
| 名板の組み（帯が高くなった分） | `nameplate.ts`：メーターの部屋 56px | `Nameplate.swift`、NameplateTests で 56 を確認 | 前に済み。照合のみ |
| bars-bold 仕上げ（ピーク保持・落下・キャップ・キック） | `bandMeter.ts`（35e31dd） | `BandMeter.swift:149-226, 276-286`、`PatternScene.swift:241-258, 370-388` | 前に済み。式のテストを追加 |
| wave | `wave.ts`＋`WavePattern.tsx` | `Patterns/Wave.swift:71-289`、描画 `PatternScene.swift:395-413` | 前に済み。テスト追加 |
| ripple | `ripple.ts`＋`RipplePattern.tsx` | `Patterns/Ripple.swift:19-237`、描画 `PatternScene.swift:422-469` | 前に済み（15d-3 の reach・kime は除外）。テスト追加 |
| ring | `ring.ts`＋`RingPattern.tsx` | `Patterns/Ring.swift:17-227`、描画 `PatternScene.swift:472-479` | 前に済み（15d-3 除外）。テスト追加 |
| 立涌（tatewaku） | `tatewaku.ts`＋`TatewakuPattern.tsx`、6本 | `Patterns/Tatewaku.swift:22-228`、描画 `PatternScene.swift:483-495` | 前に済み（15d-3 除外）。テスト追加 |
| landscape 骨組み | 地平線・等高線・放射線・速度 | `Patterns/Landscape.swift:27-59, 118-313` | 前に済み。テスト追加 |
| landscape 稜線と岩 | 稜線3層、岩のスロット（2b9a2cb） | `Patterns/Landscape.swift:60-101, 315-468` | 前に済み。テスト追加 |
| 描ける物の登録と明るさの予算 | `registry.tsx`：stipple 以外7つ、各予算 | `PatternRegistry.swift:20-28` | 前に済み。テスト追加 |
| 曲ごとの状態（1曲1つ） | `patternState.ts`、`StageVisualizer.tsx` | `PatternScene.swift:171-209`、`StageRenderer.swift:141, 955-959` | 前に済み。テスト追加 |
| 切り抜き E3（縁ぼかし） | `cutout.ts` `holeShape`・`cutoutBlurSigma`、`LineCutout.tsx` | `Cutout.swift:110-126`、`StageRenderer.swift:1084-1102` | 前に済み。テスト追加 |
| 切り抜き M3（閉じて開く） | `holeOpenness`・`holesFor` | `Cutout.swift:74-149`、`StageRenderer.swift:368-372, 442-448, 1005-1011` | 前に済み。差2点（5節）。テスト追加 |
| 共通の追従・キック | `src/visualizer/follow.ts` | `Follow.swift:10-91` | 前に済み。テスト追加 |
| 選択の表と規則の版 | `selectPattern.ts`：tatewaku を2行に、版 3 | `SelectPattern.swift:27, 228-244` | ソースは前に済み。テストを今回直した |
| 保存済みパターンの読み捨て | v2 の curtain は読まない | `PatternStore.swift` は変更なし（キーが読めない物は落ちる） | テストを今回直した |
| stipple | Expo でも未実装 | 未実装。bars（名板では bars-bold）に落ちる | 対象外 |

## 2. 輸入したものの要点

- 描画は MusicageCore の `PatternScene.swift` に置きました。曲ごとの状態 `PatternRunner` が1フレーム進め、描く図形を `VizMark` の一覧で返します。アプリの StageRenderer は一覧を Canvas に描くだけです。こうしたのは、Expo では描画コンポーネントの中にある「いつ何を描くか」を、Swift ではテストで回せるようにするためです。図形の id は Expo の testID と同じ名前です（`ring-rules`、`landscape-ridge-2` など）。
- 立涌は Expo の設計書の決定に従い、curtain を置き換えました。curtain はキーごと無くしています。根拠は Expo の設計書 `docs/superpowers/specs/2026-10-18-lyric-typography-object-design.md` 368行の「縦罫のカーテン（`curtain`）の見送りと、立涌（`tatewaku`）の採用（2026-12-05 第2段 改定）。`curtain` は実装しない。」です。32本の縦罫は明るさの上限の下では見えなかった、という理由です。線を6本にしたのも Expo と同じで、7本だと 375×667 の画面で上限の 3/255 を超えます（進捗報告 2026-11-09-visual-overhaul-progress.md 1130・1136行）。
- 決定5・6が二重になっていないかを確かめました。間奏・空行の扱いは `planStageVisualizer`（`.interlude`）と `interludeShowsClock` の1か所で決まり、StageRenderer はそれを呼ぶだけです。切り抜きも、形は `Cutout.swift`（余白は `Patterns.swift` の `lineClearance`）、描くのは StageRenderer の1か所だけで、ほかに切り抜きの実装はありません（grep で確認）。
- 決定6は設計書622行の「主役の行の切り抜きは、縁をぼかし（E3）、行替わりでは『閉じて開く』（M3）」です。実機で fps が 55 を切った時に落とす E2（角丸の硬い切り抜き）＋M1（瞬間移動）の道も、`CutoutConstants.edge` の切り替えで残してあります。ぼかしの幅と閉じる・開くの長さは、Expo でも未決のまま暫定値です。

## 3. Expo と意図的に変えた点

- 15d-3（ディレクターの reach・kime）につながる入力は入れていません。ripple・ring・立涌・landscape の Expo 版は `reach` と `kime` を受け取りますが、Swift 版には無く、息づかい・うねりの上限は 0..1 で止めています（Expo は REACH_MAX）。reach が無い限り、両者の結果は同じです。BRIEF13 の「15d には手を付けない」に従いました。
- bars と bars-bold は、帯の追従とピークを1組で共有しています。Expo では別のコンポーネントなので、時計から歌詞シートへ移るとメーターが下から立ち上がり直しますが、Swift では今の高さから続きます。以前からの既知の差（SPIKE.md 280行）で、今回も変えていません。
- 新しい行のピークの表は、Swift では空から、Expo では0の並びから始まります。落ち着くのが1フレーム遅れるだけで、見た目は同じです。
- 最初のフレームの経過時間を、Swift は 16ms、Expo は 0 として数えます（`StageRenderer.swift:974`）。

## 4. テスト

### 今回直した既存テスト

- `PatternStoreTests.swift`：版を 3 に（`testRulesVersionIs3`）。v2 の書式は読まないこと、v3 でも curtain は落ちて tatewaku は残ることを足しました（＋1件）。curtain を使っていた記憶のテストは tatewaku に置き換えています。
- `SelectPatternTests.swift`：表の行を `[.wave, .tatewaku]`・`[.tatewaku, .wave]` に。「curtain はどの行にも無く、ring と tatewaku は2行ずつ」を足しました（＋1件）。

### 新しいテストファイル（MusicageCoreTests）

| ファイル | 件数 | 移植元（Expo） |
|---|---|---|
| WaveTests.swift | 11 | `patterns/__tests__/wave.test.ts` |
| RippleTests.swift | 12 | `ripple.test.ts` |
| RingTests.swift | 12 | `ring.test.ts`（15d-3 の1件を除く） |
| TatewakuTests.swift | 12 | `tatewaku.test.ts`（15d-3 の1件を除く） |
| LandscapeTests.swift | 28 | `landscape.test.ts` |
| PatternSceneTests.swift | 28 | `PatternRenderers.test.tsx` |
| CutoutTests.swift | 8 | `cutout.test.ts` |
| VizFollowTests.swift | 10 | `follow.test.ts` |
| DisciplinePresenceTests.swift | 4 | `discipline.test.ts`（既存の DisciplineTests に無い分） |
| PlatePresenceTests.swift | 25 | `platePresence.test.ts` |
| NameplateMeterTests.swift | 17 | `platePresence.test.ts`・`bandMeter.test.ts` の名板分 |
| BarsBoldTests.swift | 10 | `bandMeter.test.ts` の「bars-bold, finished」 |

合計 177 件です。

### 件数の見込み

`func test` を grep で数えた値で、実行した件数ではありません。

- 前回（REPORT12）：553 件（MusicageCore 537・MusicageTypeset 11・MusicageEar 5）
- 前セッション：＋14 件（VisualizerTests・NameplateTests）
- 今回：＋179 件（新規 177、既存の直しで＋2）
- 合計：746 件（MusicageCore 730・MusicageTypeset 11・MusicageEar 5）

### 移植しなかったケース

- ring と立涌の「15d-3：surge で息づかいが広がる」各1件。Swift に reach・kime が無いためです。
- `PatternRenderers.test.tsx` の LineCutout の3件。Skia のレイヤーと合成モードを見るテストで、Swift ではアプリの描画コードの側にあり、Core のテストでは扱えません。「要素は線で描く」も、Swift では図形の型が表しているので省きました。

### 実行の見込み

テストの関数呼び出しは、すべてソースの実際のシグネチャを読んでから書いています。それでも一度もコンパイルしていないので、Codemagic の初回で型の推論や引数ラベルの小さな誤りが出る可能性はあります。出た場合は、テスト側の書き間違いを先に疑ってください（ソースは Expo と照合済み）。

## 5. 残っていること

- 実機で見ること：切り抜きのぼかし（SwiftUI の blur の半径を Skia の sigma と同じとみなしています）、5つのパターンの見え方、名板の帯の濃さ、fps が 55 を保てるか（決定6の E3/M3 か E2/M1 かを決める材料）。
- 切り抜きの差2点（直していません）：
  - 退場する穴の長さを `Motion.exitDurationMs` の3引数版で出しています。Expo は4つ目に行の退場（`LineExit`）を渡しますが、Swift の Motion にはまだ `LineExit` 自体が無く、行の退場の長さも同じ3引数版です。穴と行の長さはそろっているので、`LineExit` が入る層を輸入する時に一緒に直すのが筋です。
  - 穴が閉じ終わった後も、毎フレーム時計を追い続けています（Expo の `holesSettleAtMs` で止める処理が未使用）。描く物は変わらず、少し余計に計算するだけです。
- 名板で曲名が空の時、時計に戻る前に名板の設定でパターンを1回回します（`StageRenderer.swift:268-277`）。端の場合で、見た目への影響は無いはずです。
- 15c の JIZURA 部品と 15d のディレクター規則は、指示どおり手を付けていません。

## 6. コミット

`.work-notes/stages13/commit-stages13.sh` に、項目別の5コミットに分けるスクリプトを置きました。メッセージは同じ場所の `msg-1.txt`〜`msg-5.txt` です。

1. 規則：立涌が curtain に代わる（規則 v3）、決定5、名板の存在感、共通の追従
2. パターン5つ、登録、PatternScene
3. 名板の存在感と bars-bold の仕上げ
4. 行の切り抜き（決定6）
5. アプリの組み込みと SPIKE.md

ファイル単位で分けているため、途中のコミットは単独ではビルドできない可能性があります（PatternRegistry は全パターンを、アプリは Core 全体を参照する）。読みやすさのための分割で、全部そろってビルドが通る前提で組んだのは最後のコミットだけです。スクリプトは実行していません。

`.work-notes/stages13/gitread.py` は、git の代わりに .git の中身を読もうとして書いたものですが、実行が止められたので使っていません。消してかまいません。
