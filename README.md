# MUSICAGE Swift（比較用の並行構築）

MUSICAGE を Swift で作り直した場合を確かめるためのリポジトリです。**正は Expo 版（`musicage`）**で、こちらは実機で比べて残す方を決めるための並行構築です。仕様の正本も Expo 版の設計書で、このリポジトリは設計書を持ちません。

フェーズ 1 のスパイク（難所だけを実機で試す試作）として始まり、2026-12-01 に製品形へ引き上げました：舞台（同期歌詞＋拍連動の演出）・耳（ShazamKit の継続認識＋LRCLIB）・設定・計測（開発用）の 4 タブと Watch コンパニオンで、Expo 版フェーズ 2 相当の機能を持ちます。スパイクの記録と製品化の内容は [SPIKE.md](SPIKE.md)（§8 が製品化）、Watch は [WATCH.md](WATCH.md) にあります。経緯と計画は検討書 `musicage-review/swift-migration-study.md` を参照してください。

## 写した元

| 物 | 元 | コミット |
| --- | --- | --- |
| 耳の DSP（`EarAnalyzer.swift`） | Expo 版 `modules/expo-musicage-ear/ios/EarAnalyzer.swift` | 63e4e68 |
| 耳のマイク部分（`EarListener.swift`） | 同 `ExpoMusicageEarModule.swift` から ExpoModulesCore と ShazamKit を外したもの | 63e4e68 |
| 動きの式（`Motion.swift`、製品化で全量） | 同 `src/typesetting/motion.ts`（入り 9 種・滞留 5 種・拍頭アンカー） | 63e4e68 |
| 縦組みの置き方（`SpikeLayout.swift`） | 同 `src/typesetting/layout.ts`（`verticalOrigin` と回転・寄せの字の集合） | 63e4e68 |
| 拍エンジンとサージ（`MusicageCore/Beat/`） | 同 `src/beat/`（beatEngine / energyProfile） | 63e4e68 |
| 演出の規則（`MusicageCore/Direction/`） | 同 `src/direction/` と `src/typesetting/` の色まわり | 63e4e68 |
| 認識と同期歌詞（`MusicageCore/Recognition/`・`Sync/`） | 同 `src/recognition/`・`src/sync/` | 63e4e68 |
| 質感 4 種（`TextureShaders.metal`） | 同 `src/textures/`（paper / grain / void / scan） | 63e4e68 |
| 設定（`MusicageCore/Settings/`） | 同 `src/settings/settingsStore.ts`（形式互換＋表示設定を追加） | 63e4e68 |
| 同梱フォント 7 ファイル（`Fonts/`） | 同 `assets/fonts/`（OFL、`LICENSES.md` ごと） | 63e4e68 |

フォントの `.ttf` はこのリポジトリでは追跡しません（バイナリで大きく、送信経路に載らないため）。クローン後に `sh tools/fetch_fonts.sh` を1回流すと、Expo 版リポジトリから同一ファイル（バイト単位で一致を確認済み）を取得して `Fonts/` に置きます。Codemagic ではビルド手順の最初に自動で取得します。

Expo 版の耳が変わった時は、こちらの写しとの差を確かめます（検討書 §5.2）。

## 構成

`pocket-agent-ios` と同じく、XcodeGen とローカルの Swift パッケージと Codemagic の組み合わせで、Mac なしで TestFlight まで出せる形にしています。

```text
musicage-swift/
  project.yml            XcodeGen。.xcodeproj は CI で生成し、コミットしない
  codemagic.yaml         Swift 版だけの TestFlight ワークフロー（手動開始）
  App/MusicageSpike/     スパイクのアプリ（字形・計測・耳の 3 画面）
  Packages/
    MusicageCore/        純ロジック。Foundation だけに依存（動き、縦組みの置き方、fps 計測、golden の形式）
    MusicageTypeset/     Core Text の計測と字の輪郭
    MusicageEar/         耳（AVFoundation、Accelerate）。ShazamKit はまだ入れていない
  Golden/                Expo 版との照合データ（advance-golden.json）
  Fonts/                 同梱フォント
  tools/                 補助スクリプト（仮アイコンの生成）
```

`MusicageCore` を Apple のフレームワークから切り離しているのは、Watch のターゲットからそのまま使えるようにするためです。

スパイクの間は、Swift 6 のコンパイラを Swift 5 の言語モードで使っています。厳密な並行性チェックのエラーで最初のクラウドビルドが止まるのを避けるためで、本格移植に入ったら 6 に上げます。

## バンドル ID と表示名

- バンドル ID は仮に `com.musicage.app.swift` としています。**確定は App Store Connect にアプリを登録する時**で、変えるなら `project.yml` と `codemagic.yaml` の 2 か所を合わせて直します。
- Expo 版と同じ ID では TestFlight に並べられず、端末でも上書きになるため、別 ID・別アプリ登録が必要です（検討書 §3.3）。
- ホーム画面の表示名は「MUSICAGE Swift」です。アイコンは Expo 版と見分けるための仮の物で、ビルド時に `tools/make_spike_icon.py` が生成します。

## ビルド

この開発環境には Xcode も Swift のツールチェーンも無いため、コンパイルの確認は Codemagic のクラウドビルドだけで行います。Codemagic 側の準備は `codemagic.yaml` の冒頭と SPIKE.md の「佐事の手作業」に書いてあります。

パッケージのテストは、Codemagic の macOS 上で `swift test --package-path Packages/<名前>` として回ります（失敗してもビルドは止めず、結果だけログに残します）。
