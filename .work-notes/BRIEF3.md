# MUSICAGE Swift 作業指示・第3弾（2026-12-03、SongShift の音量変化バグ修正）

あなたは実装担当です。対象リポジトリは ~/workspace/projects/musicage-swift（以下 Swift 版）。Expo 版 ~/workspace/projects/musicage は読み取りのみで、絶対に変更しないこと。

## 背景（原因は特定済み）

- Codemagic ビルド #12（2026-12-03夜）でテスト 454件中453件合格。落ちたのは `SongShiftTests.testASustainedChangeOfTheLevelAloneIsReportedToo`（SongFollowTests.swift:80）だけ。
- これは Expo 側で同日に本物のバグとして確認・修正済みのものと同じ問題。Expo の songShift は、音量だけが 16dB 上がる変化に対し、参照が新しい音に引っ張られて偏差が 11dB 付近で頭打ちになり、12dB の閾値に届かず報告しなかった。
- Expo 側の修正（コミット ca88797 の src/recognition/songShift.ts に入っている）：参照への積み込みを「今のフレームそのものが参照から外れていない場合」に限定する。つまり `!shifted` の分岐で、遅れて追従するフォロワー（recent/heard）ではなく今のフレーム（now）を参照と比較し、外れていたら参照へ積み込まない。コメントに「a 16 dB step of the level topped out near 11 dB that way」と経緯が書いてある。
- Swift 版の SongShift.swift は Expo の修正前の版を移植したもので、このガードが無い。`!shifted` の分岐で `now` を無条件に参照へ積み込んでいるため、同じく 11dB 付近で頭打ちになる。

## やること

1. Expo 版 ca88797 の src/recognition/songShift.ts のガード部分を読み、Swift 版 SongShift.swift の `!shifted` 分岐へ同じガードを移植する。閾値（balance 6dB、level 12dB）や参照の信頼条件（20秒）は Expo と同じにすること。テストの期待値（音量だけの持続変化も1回報告する）は変えないこと。
2. 他の SongShift テストの期待値が変わらないことを、テストファイル（SongFollowTests.swift）と Expo 側テスト（src/recognition/__tests__/songShift.test.ts）を突き合わせて確認する。
3. 変更は1コミットにまとめる（user.name "Muse (aibou)"、user.email "hachibader@gmail.com"）。git add/commit が許可されない環境なら .work-notes/stages3/ へコミット用スクリプトを残すこと。push はしない。

## 制約

- 実在曲の歌詞・曲名をコードやフィクスチャに書かない。
- この VM には Swift/Xcode が無くコンパイル確認はできない。書き終えたらファイルを目視で再点検すること。

## 報告

最終報告を ~/workspace/projects/musicage-swift/.work-notes/REPORT3.md に日本語で書くこと：
- やったこと（変更ファイル、コミットまたはスクリプトの場所）
- 移植した Expo 側の修正の要点
- 実行したテストと結果（この VM では実行できないものは「未検証」と明記）
- 次の推奨作業（次回ビルドで確認すること）
