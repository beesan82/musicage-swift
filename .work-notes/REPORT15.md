# REPORT15：実機で視覚効果が見えない問題の調査と修正

## 結論

調査項目 1〜5 では、値域・閾値・幾何・倍率のどれも Expo と同じ値で、Swift だけにある数値の食い違いは見つからなかった。両版で振る舞いが違うのは、端末の「視差効果を減らす」（Reduce Motion）の扱いだけだった。

- Expo：`App.tsx:13` が `<MusicageApp chromeFonts={chromeFonts} />` で `reducedMotion` を渡しておらず、`MusicageApp.tsx:82` の既定値 `false` のまま動く。端末の設定は一度も読まれない。
- Swift：`StageView.swift` が `@Environment(\.accessibilityReduceMotion)` を読んで、描画全体に渡している。

この設定が ON の端末では、Swift 版は本人の報告どおりの見た目になる。パターンは全部止まり（`bars` は高さ 3pt の平らな罫）、字は入りも拍の動きも無くなって行が入れ替わるだけになり、グローとカメラも消える。症状 3 つを 1 つで説明できる原因はこれしか見つからなかった。ただし、本人の iPhone でこの設定が ON かどうかは確かめていない。

そこで、アクセシビリティ対応を勝手に外すことはせず、開発用の切替「視差効果を減らすを無視」を置いて、実機でひと目で確かめられるようにした。指示書の A（診断オーバーレイ）と B（パターンの強制指定）も実装した。

## やったこと

### 変更したファイル

Core（`Packages/MusicageCore`）

- `Sources/MusicageCore/Visualizer/StageDiagnostics.swift`（新規）
  - `planStageVisualizer(stage:songPattern:drawable:override:)`：`override` が nil なら従来の計画をそのまま返す。指定があれば、そのパターンをどのステージでも要求し、従来と同じ代替（描けない `stipple` は `bars`、銘板では `bars-bold`）、存在感、同期行の後ろでの 0.6 倍と切り抜きを通す。
  - `StageDiagnosticReadout` と `stageDiagnosticLines`：オーバーレイの表示内容（数値のみ）。
  - `PatternSourceState`：曲のパターンがどこから来たか（曲なし／観測中／観測で決定／記憶から／観測打ち切り）。
- `Sources/MusicageCore/Visualizer/SelectPattern.swift`：`PatternObserver` に、聴いた時間と経過時間を読むだけのプロパティ（`heardSoFarMs`、`elapsedSoFarMs`）を足した。選択の中身は変えていない。
- `Tests/MusicageCoreTests/StageDiagnosticsTests.swift`（新規、6 件）

App（`App/MusicageSpike`）

- `Stage/StageDiagnosticOverlay.swift`（新規）：画面左上、ワードマークの下に 9pt 等幅の数値を 0.1 秒ごとに出す。タッチは受けない。
- `Stage/StageModel.swift`：開発用の 3 つの状態（`diagnosticsOverlay`、`patternOverride`、`ignoreSystemReduceMotion`。どれも既定は OFF・自動で、保存しない）、観測されない最新フレーム `latestFrame`、観測打ち切りの記録、`patternSource`。
- `Stage/StageRenderer.swift`：`drawVisualizer` の計画を `override:` 付きに替え、上書きはここ 1 か所だけで割り込む。間奏で時計を出すかとランプの位置も、実際に描くパターンに合わせる。最後の計画とステージを記録する。
- `Stage/StageView.swift`：Canvas とバーンイン対策のずらしに渡す Reduce Motion を「端末の設定かつ、無視の切替が OFF」にした。オーバーレイを載せた。
- `Settings/SettingsView.swift`：「開発用」に「診断オーバーレイ」「パターン」（自動＋全 8 キー）「視差効果を減らすを無視」を足した。15c サンプラの切替とは独立していて、同時に ON にできる。

`.work-notes/stages15/` に `commit-stages15.sh` と `msg-1.txt`・`msg-2.txt` を置いた（Core と App の 2 コミット）。git は実行していない。

## 調査結果

### 1. 耳の値域：無実

- Swift の `EarAnalyzer.swift` は Expo の `modules/expo-musicage-ear/ios/EarAnalyzer.swift` と diff を取り、違いはアクセス修飾子とコメントだけだった。DSP は同一。
- 値域はどちらも 0〜1。RMS を dBFS にし、−72〜−12 dB を 0〜1 に線形に写してから平方根を取る（`energy(fromRms:)`）。
- オーディオセッションとグラフも同一（`.playAndRecord`／`.measurement`／`.mixWithOthers`、入力→48kHz モノラルのミキサー→音量 0 のメイン、`bufferSize: 1024` のタップ）。
- Expo の JS 側は `mapNative.ts` で `clamp01` をかけるだけで、追加の変換は無い。Swift もフレームをそのまま `BeatEngine`・包絡線・`PatternObserver`・`EnergyProfile` に渡している。二重変換も変換漏れも無い。
- 受け側の想定も同じ尺度だった。`BeatConstants.silenceRms = 0.018`（約 −72.0 dBFS）、オンセットの下限 0.02、`vizReading` は `earLevelDb` で dBFS に戻してから (dB+68)/30 に写す。

### 2. パターン選択：Swift と Expo は同じ。偏りは両版共通

閾値・観測窓・表・`gaveUp` の条件は、`selectPattern.ts` と一致した（観測 8,000ms、上限 20,000ms、1 フレーム最大 100ms、−58／−46 dB、低域 +3 dB、高域 −7 dB、信頼度 0.55／0.3、ばらつき 0.03／0.08、テンポの被覆 0.5）。Swift で観測が途中で捨てられる経路も探したが、再認識の間も `recognition.result` は保たれ（`RecognitionController.swift:96` など）、観測は新しい trackId でだけ作り直される。

「大抵 bars」に見える理由は、両版共通の規則の中にある。

- 時計は常に `bars`。
- 曲が確定してから音を 8 秒聴くまでは `bars`。
- 表の 3 行目（高域が勝つ）は `stipple` と `ring` の 2 択だが、`stipple` には描画が無いので、同期ステージでは `bars` になる。つまりこの行の 1/2 が `bars`。
- 6 行目（どれにも当たらない）は `ring`・`bars-bold`・`bars` の 3 択で、1/3 が `bars`、`bars-bold` を含めると 2/3 が足元の罫。2 行目も 1/2 が `bars-bold`。
- 背面型は、同期行の後ろで不透明度が最大 0.45×0.6＝0.27、線幅 1〜1.5pt で、行の周り 16pt は切り抜かれる。設計どおり淡いので、足元の罫より目に入りにくい。

閾値は Expo のコメントでも「実機でまだ調整していない」（`selectPattern.ts` 冒頭）とされている。Swift だけ変えると両版がずれるので、今回は触っていない。

### 3. 同期ステージのパターン描画：無実

- `planStageVisualizer` の presence と opacityScale は Expo と同じ（同期・間奏の背面型だけ 0.6、切り抜きあり。足元型は 1）。
- 足元の罫の基線は `area.bottom`＝見出し行の基線＋ascent−24。iPhone 15（たぶん 393×852pt、下の安全域 34pt）では基線がおよそ y≈642、罫はその上 3〜36pt に立ち、画面内に収まる。Expo の `layout.ts` と同じ式。
- 罫は 24 本×2pt、不透明度 0.7。帯域が −55 dBFS なら `vizReading`＝0.43 で、高さは 3+33×0.43×形状係数（0.72〜1）＝13〜17pt になる。
- 背面型の切り抜き（決定 6）は `clearsLine` のときだけで、足元型にはかからない。
- 描画の仕組み（レイヤーの不透明度、マークごとの不透明度）は歌詞のグリフと同じ経路で、グリフは実機で見えている。

### 4. 微細組版：無実

`StageSceneBuilder.lineScene` が `StageLayout.layoutLine(..., micro: true)` を呼び、同期の現在行の描画経路に入っている（`StageRenderer.swift` の `drawSynced` → `builder.lineScene`）。倍率と字詰めは Expo と同じ値だった。

| 対象 | 値 |
|---|---|
| 小書きかな | 送り ×0.86 |
| 長音 | 送り ×0.94 |
| ほかのかな | 送り ×0.90 |
| 一字の助詞 | 大きさ ×0.78 |
| 3 字以上の行の頭（漢字・かな） | 大きさ ×1.18 |
| ラテン文字 | 大きさ ×1.08、和文との境に 0.2em |

微細組版は静的な規則で、拍でも時間でも動かない。「字の動き」は微細組版ではなく、下の Motion の担当になる。

### 5. サージ／グロー／太字縁取り：Swift と Expo は同じ

- サージは `EnergyProfile` の定数と式が Expo と一致した（100ms ごと、8 小節の窓を 8〜32 秒に制限、64 ビン、上位 30%、幅の下限 0.08、信頼度 0.5 以上、無音明けから 8 秒、履歴 16 秒、立ち上がり 600ms・戻り 1,500ms）。
- そのため、音響のサージが出るのは早くても「窓の長さ＋16 秒」後になる。120 BPM なら窓 16 秒で 32 秒、90 BPM なら約 43 秒。1 秒を超えるフレームの途切れで最初からやり直しになる。2 回以上歌われる行（accent）では、サージの目標が 1 になるので、こちらは曲の最初から効く。
- グローは pulse×surge（信頼度 0.5 未満は ×0.25）、半径 8px・不透明度 0.9 が最大。太字の縁取りは 0.02×字の大きさ×pulse×低域で、サージとは関係ない。どれも Expo と同じ。
- 拍の pulse は、最後のオンセットからの経過で exp(−Δt/120ms) を出す。字への配線は `lineInput` → `MotionInput(lastOnsetAtMs:)` で届いている。
- 両版共通の弱まりが 1 つある。Apple のドキュメントではタップの要求サイズの範囲は 100〜400ms なので、`bufferSize: 1024`（約 21ms）は、たぶん 100ms（4,800 サンプル＝5 フレーム）にまとめて届いている。そうだとすると、オンセットの印は届いた時点で 0〜100ms 古く、最初に描かれる pulse は 1.0 ではなく 0.43〜1.0（平均でたぶん 0.66 前後）になる。Expo も同じ作りなので、今回の差の原因ではない。オーバーレイの frame 欄で確かめられる。

### Swift だけの違い：Reduce Motion

Swift で `reduceMotion` が true のとき、止まるものは次のとおり。

- パターン：`PatternRunner.step` がフレームを回さず `rest` にする。`bars`／`bars-bold` は高さ 3pt で止まり、ring・立涌・landscape も止まった絵になる。ripple は不透明度 0.2（同期の背面なら ×0.6）の静止した輪 2 つ。
- 字：`Motion` が変形を返さない（`Motion.swift:454`）。入り・拍の pulse／shake／breathe／drift が無くなり、去る行は即座に消える。
- グロー（`glowEnabled`）、beat-breath のカメラ、風鈴と掛軸の動き、質感の時間、バーンイン対策のずらしも止まる。

Expo には同じ分岐があるが、端末の設定が渡らないので常に false で動く。本人が Expo で罫が動くのを見ていて、Swift では見えないことと矛盾しない。

### 範囲外の差（今回の原因ではない）

Expo には、Swift に移していない 15d がある。15d-3（字と背面の関係づけ：サージで背面の振れ幅を最大 1.35 倍、キメ行の着地に背面が 1 回応える、`bars` から曲のパターンへの切替を行の境に寄せる、閃光の色）と、ブランチ `feat/15d-stage1` の 15d-1（区間のパレット、強い動きをキメ行に取っておく規則）。Swift のディレクターは 63e4e68 時点の版で、BRIEF13・14 で「手を付けない」とされている。旧版でも入りと保持は一通り使うので、「動きが見えない」の説明にはならない。

## 実行したテストと結果

この VM には Swift のツールチェーンが無く、ビルドもテストも回していない（未検証）。次の Codemagic ビルドで確かめる必要がある。

- 新規テスト `StageDiagnosticsTests`（6 件）
  - 上書きなしの計画が、全ステージ×全パターン（＋nil）×3 種の描画可否で従来の計画と一致すること。
  - 上書きがどのステージでも要求され、存在感が従来どおりであること。
  - 同期・間奏の背面型の上書きが 0.6 倍・切り抜きありになり、時計では 1 倍になること。
  - `stipple` の上書きが同期で `bars`、銘板で `bars-bold` になること。
  - レベルの dBFS 表示（0 → -inf、1 → −12.0、0.5 → −57.0、NaN → -inf）。
  - 表示行に「要求→描画」、Reduce Motion、フレームの遅れが出ること。
- 既存のテストは、関数を足しただけで既存の署名は変えていないので、壊れないはず。

## 実機で確かめる必要があること

最初に、iPhone の「設定 → アクセシビリティ → 動作 → 視差効果を減らす」が ON かどうかを見てほしい。ON なら、上の説明がそのまま当てはまる。

次に、アプリの設定シートの「開発用」で「診断オーバーレイ」を ON にして、曲を流す。見方は次のとおり。

- 1〜2 行目 `rms／low／mid／high 0.61(-49.7)`：耳の値と dBFS。音楽が鳴っていて 0.00(-inf) のままなら耳が死んでいる。−58 dB を下回るとパターン選択では「静か」、−46 dB 以上で「大きい」と判定される。
- 3 行目 `energy … surge 0.00`：surge は、accent の行か、曲の確定から 30 秒以上鳴り続けたあとでないと上がらない。
- 4 行目 `bpm／conf／pulse`：拍が取れていれば bpm に数字が出て、pulse が拍ごとに跳ねる。conf が 0.5 未満の間は、拍の動きが 1/4 に弱められる。
- 5 行目 `frame 42ms`：最新フレームの古さ。0〜120ms くらいで揺れていれば正常（たぶん 100ms ごとにまとめて届いている）。数秒単位で増え続けるなら耳が止まっている。大きく負なら時計の基準がずれている。
- 6 行目 `pattern stipple→bars 観測中 3.2/8s`：要求したパターン→実際に描いたパターン、その出どころ。
- 7 行目 `視差効果を減らす ON（動き停止中）`：ON ならステージの動きは止まっている。

切り分けの手順：

1. 7 行目が ON なら、「視差効果を減らすを無視」を ON にする。パターンと字が動き出せば、原因はこれで確定。
2. 7 行目が OFF のまま見えないなら、「パターン」で `bars` から `landscape` まで順に強制して、描画側が生きているかを見る。
3. 強制すると見えるのに自動では見えないなら、6 行目の出どころと、既存の「パターンの読み」（規則と観測値）を控えてほしい。選択の閾値を調整する材料になる。

## 人にお願いすること

- 上の「視差効果を減らす」の確認。
- Codemagic でビルドとテストを回すこと（この VM ではコンパイルできない）。
- `sh .work-notes/stages15/commit-stages15.sh` でのコミット（stages14 の 3 本を流していなければ先に）。
- 判断：原因が Reduce Motion だった場合、製品としてどうするか。
  - (a) Expo に合わせて端末の設定を無視する。
  - (b) 設定を尊重したまま、止めすぎない形にする（たとえば、入りの大きな動きだけ止めて、罫の高さと拍の小さな動きは残す）。
  - (c) アプリの設定に項目を作る。

  私なら (b) にする。アクセシビリティの設定を黙って外すのは避けたく、一方で罫の高さの変化は「動き」というより計器なので、止める必要は薄いと思う。ただ、Expo 側の方針にも関わるので決めてほしい。

## 次の推奨作業

- 実機の結果で原因が Reduce Motion と確定したら、上の判断に沿って Swift（と、必要なら Expo）の分岐を直す。
- オーバーレイで実機の dBFS が取れたら、パターン選択の閾値（−58／−46 dB、低域 +3 dB、高域 −7 dB）と、`stipple` が同期ステージで `bars` に落ちる点を、Expo 側で見直す。両版共通の「大抵 bars」はここに効く。
- 15d（15d-3 の字と背面の関係づけ、15d-1 のディレクター規則）を Swift に移すかどうかは、Expo 側で実機確認が済んでから決める。
