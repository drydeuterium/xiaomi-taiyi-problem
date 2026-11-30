# HyperOS: AI リソース「.taiyi」の無限増殖

**日本語版**（English follows below）

**状況**: 2026-11-15 に Xiaomi 日本カスタマーサービスへ報告済み。受付番号 `X26111541474`。
回答は「キャリアモデルにつき販売元へ」。修正は未提供。純正・非 root 環境で再現。

| 項目 | 内容 |
|---|---|
| 機種 | Xiaomi 14T Pro（`A402XM` / `rothko_jp`、SoftBank 日本向けキャリアモデル） |
| ROM | HyperOS `OS3.0.4.0.WNNJPSB` / Android 16（SDK 36） |
| 登録元 | `com.xiaomi.aiservice` `3.1.7_65de523_260111_exp`（310067） |
| 別名生成 | `com.android.providers.downloads` `25.02.07.109` |
| 累計削除量 | 約 13 GB |

## 概要

`com.xiaomi.aiservice`（Taiyi フレームワーク）が同一ファイル名を Android の
`DownloadManager` へ反復登録する。HyperOS の DownloadProvider は宛先が既存の場合、
上書きもエラーも実施せず `-1`、`-2` の別名で保存する。正常系ではインストール完了後に
ステージ済みファイルを削除するが、`tag` / `wps` / `ai_search` / `ocr_baidu` では
削除が実行されず、リトライ毎に複製が蓄積する。

設定の「Wi-Fi で自動アップデート」を OFF にしても停止しない。UI に削除・リセット手段は存在しない。

## 発生箇所

```
/sdcard/Android/data/com.xiaomi.aiservice/files/download/taiyi/plugin/<リソース>/<バージョン>/
```

アプリ専用外部領域のため、通常のファイル管理アプリからは参照不可。`find /sdcard` も
`Android/data` へ進入しない。

## 実測

| 日付 | ディレクトリ | 個数 | 容量 |
|---|---|---|---|
| 2026-09-30 | `plugin/tag/7/` | 81（最大 `tag_new-162.taiyi`） | 5.9 GB |
| 2026-09-30 | `plugin/tag/5/` | 176（最大 `tag2-316.taiyi`） | 4.9 GB |
| 2026-11-15 | `plugin/wps/4/` | 56（`-1-1` 〜 `-1-55`） | 851 MB |
| 2026-11-15 | `plugin/ai_search_mtk/7/` | 106（`-3-1` 〜 `-3-105`） | 1.3 MB |
| 2026-11-22 | `plugin/ocr_plugin_baidu/3/` | 30 | 557 MB |
| 2026-11-22 | `model/ocr_model_baidu/2/` | 30（`…-1.taiyi-N.model`） | 341 MB |
| 2026-11-28 | `plugin/ocr_plugin_baidu/3/` ほか | 36（suspend 後の追加分） | 360 MB |

- ディレクトリ内の複製はすべてバイト単位で同一（78,552,271 B のファイルは `md5 27605b3a…`）
- 78 MB の複製が 2 分間に 100 個以上生成された事例あり
- 生成日の集中: 08-07/08/18/22/24/26/28/29/30/31、09-07/10/19/20/24、10-19/24/30、11-22/28
- `.taiyi` のみならず `.model` にも同一現象（`…-1.taiyi-19.model`、11.9 MB 等）

## 原因（logcat により確認）

```
Taiyi-Service(aiservice:main)-AIConfigurations: statisticsResource framework_f3 7 required but not found!
Taiyi-Download-TaiyiDownloader: downloadFileInner start:
   DownloadFile(id=framework_f3:7, name=plugin-framework-framework_f3-7.taiyi, ...)
Taiyi-Download-MIDownloadManager: start framework_f3:7 enqueue = 16054
DownloadManager_Job: use xunlei (false) , id=16054,tid=260 frompackage=com.xiaomi.aiservice,
   uri=https://ai-model-cdn-intl.engine.miui.com/ai-taiyi-platform-bucket/deploy/plugin/<uuid>/...
DownloadManager: Deleting .../framework_f3/7/plugin-framework-framework_f3-7.taiyi via provider delete
```

1. `com.xiaomi.aiservice` が固定の宛先 URI で `DownloadManager.enqueue()` を反復実行する
2. 宛先が既存の場合、DownloadProvider が
   `generateAvailableFilenameLocked` / `isFilenameAvailableLocked`（Xunlei 系
   `FileDownloader$DownloadFilenameCreateListener`）により別名を生成する
3. 正常系は `installSync` の直後にステージ済みファイルを削除する（`framework_f3` で確認）
4. `tag` / `wps` / `ai_search` / `ocr_baidu` では当該削除が実行されない
5. `wps` はインストール自体が未完了（`/data/user_de/0/com.xiaomi.aiservice/taiyi/plugin/` に
   `wps` ディレクトリが存在しない）ため `statisticsResource wps 4 required but not found!` が
   解消せず、ダウンロードが反復される

詳細: [`evidence/log-excerpt.txt`](evidence/log-excerpt.txt)

## 滞留キュー（増殖の主要因）

アプリは同一リソースの保留中存在を確認しない。Wi-Fi 未接続の期間中に `checkDownloadAll` の
実行毎に `DownloadManager` の行が追加され、Wi-Fi 接続時に一斉実行される。

```
Download #16598: ocr-ocr_baidu-1.taiyi  destination=4 status=195
   notificationpackage=com.xiaomi.aiservice  uid=10428  allowed_network_types=2 (Wi-Fi のみ)
Download #16597: source_generalocr-1.taiyi.model  uid=10428
Download #16596: ...aisearch_qnn-3.taiyi          uid=10428
```

- 保留 21 件、すべて `uid=10428`、すべて `status=195`（`STATUS_WAITING_FOR_NETWORK`）
- `destination=4`（`DESTINATION_FILE_URI`）、`_data=null` のため、システムの「ダウンロード」
  アプリには名称なしの「キューに登録済み」として表示される
- 同一 3 リソースが `#16585` 〜 `#16598` まで重複登録されていた

詳細: [`evidence/2026-11-26-queued-downloads.txt`](evidence/2026-11-26-queued-downloads.txt)

## 停止操作の無効

| 操作 | 結果 |
|---|---|
| 設定「モデルを管理」→「Wi-Fi で自動アップデート」OFF | 停止せず（11-22、11-28 にも増加） |
| `adb shell pm clear com.android.providers.downloads` | キュー消去は成功。再発は継続 |
| `adb shell cmd package suspend --user 0 com.xiaomi.aiservice` | 停止せず（11-28 に 36 個 / 約 360 MB 増加） |
| `adb shell pm disable-user --user 0 com.xiaomi.aiservice` | HyperOS により拒否（`Cannot disable system packages`） |

`content://downloads/all_downloads` への削除は shell 権限では拒否
（`ACCESS_ALL_DOWNLOADS` 必須）。

## 影響

- ストレージ消費（1 回の症状で最大 11.7 GB、累計約 13 GB）
- 同一 78 MB の反復取得による通信量・バッテリー消費
- 原因の特定が困難なため、初期化を促される事例に接続

## 回避策

連番の複製のみを削除する（基準名は保持、基準名なしの 2 件以上の群は全削除）。
`.taiyi` と `.model` の双方を対象とする。

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\cleanup_taiyi.ps1           # 事前確認
powershell -ExecutionPolicy Bypass -File .\scripts\cleanup_taiyi.ps1 -Execute  # 削除
```

端末内（toybox sh）版: [`scripts/taiyi_clean.sh`](scripts/taiyi_clean.sh) —
`sh taiyi_clean.sh list|delete`

証拠保全用: [`scripts/capture_evidence.ps1`](scripts/capture_evidence.ps1)
（削除前に実行）。

## 修正要望（Xiaomi 向け）

1. インストール完了後、**失敗時も含めて**ステージ済み `.taiyi` を削除する
2. 宛先が既存の場合は再取得せず再利用、または上書きする
3. 保留中の同一リソースを重複登録しない（キュー投入前の重複排除）
4. インストール失敗リソースに対して再試行回数の上限とバックオフを設定する
5. ユーザーが失敗リソースを削除・リセットできる UI を提供する

## 経緯

- 2026-08 上旬〜 断続的に発生
- 2026-09-30 原因特定、約 11 GB 削除
- 2026-11-15 Xiaomi 日本窓口へ報告（受付番号 `X26111541474`）、「販売元へ」との回答
- 2026-11-22 別リソースで再発（`ocr_baidu`、`.model`）
- 2026-11-26 滞留キュー 21 件を確認、設定 OFF・キュー消去・suspend を実施
- 2026-11-28 suspend 後も 36 個 / 約 360 MB 増加
- 2026-11-30 再削除（累計約 13 GB）、SoftBank 店頭にて技術窓口への取り次ぎを依頼

## リポジトリ構成

```
docs/      概要スライド（PDF）、詳細レポート（PDF）、表紙（PNG）、調査記録、報告文、Xiaomi 回答
evidence/  ls -la 実出力、logcat 抜粋、滞留キュー、UI ダンプ、画面キャプチャ、dumpsys
scripts/   証拠保全、重複削除（PowerShell / sh）、常駐ガード
outreach/  Xiaomi / SoftBank / Xiaomi Community / X 向け送付文
```

Xiaomi のバイナリ（APK / DEX / モデル）は不含。テキスト証拠と自作スクリプトのみを収録。

---

# English

**Status:** reported to Xiaomi Japan customer service on 2026-11-15 (ticket `X26111541474`) —
answered "carrier model, contact the seller". No fix. Reproduces on stock, unrooted firmware.

| | |
|---|---|
| Device | Xiaomi 14T Pro (`A402XM` / `rothko_jp`, SoftBank JP carrier model) |
| ROM | HyperOS `OS3.0.4.0.WNNJPSB` / Android 16 (SDK 36) |
| Enqueues downloads | `com.xiaomi.aiservice` `3.1.7_65de523_260111_exp` (310067) |
| Renames files | `com.android.providers.downloads` `25.02.07.109` |
| Removed so far | ~13 GB |

## Summary

`com.xiaomi.aiservice` (the Taiyi framework) re-enqueues the **same** destination filename to
Android's `DownloadManager`. HyperOS's DownloadProvider never overwrites or fails on an existing
destination — it appends `-1`, `-2`, … and stores another copy. The happy path deletes the staged
file right after `installSync` (confirmed on `framework_f3`), but for `tag`, `wps`, `ai_search`
and `ocr_baidu` that cleanup never runs, so every retry leaves another copy behind. It never
deduplicates pending requests either, so off-Wi-Fi periods accumulate rows that all fire at once.

Turning **Settings → Model management → "Wi-Fi auto update" OFF does not stop it**, and there is
no UI to delete or reset a failed resource.

## Location

```
/sdcard/Android/data/com.xiaomi.aiservice/files/download/taiyi/plugin/<resource>/<version>/
```

App-private external storage: invisible to the Files app, and `find /sdcard` does not descend
into `Android/data` (FUSE).

## Observed

| Date | Directory | Files | Size |
|---|---|---|---|
| 2026-09-30 | `plugin/tag/7/` | 81 (up to `tag_new-162.taiyi`) | 5.9 GB |
| 2026-09-30 | `plugin/tag/5/` | 176 (up to `tag2-316.taiyi`) | 4.9 GB |
| 2026-11-15 | `plugin/wps/4/` | 56 | 851 MB |
| 2026-11-15 | `plugin/ai_search_mtk/7/` | 106 | 1.3 MB |
| 2026-11-22 | `plugin/ocr_plugin_baidu/3/` | 30 | 557 MB |
| 2026-11-22 | `model/ocr_model_baidu/2/` | 30 `.model` files | 341 MB |
| 2026-11-28 | several | 36 (after suspension) | 360 MB |

- Every copy in a directory is **byte-identical** (`md5 27605b3a…` for the 78,552,271 B files)
- ~100 copies of a 78 MB file appeared within ~2 minutes
- `.model` payloads get the same treatment (`…-1.taiyi-19.model`, 11.9 MB each)

## Root cause (from logcat)

```
Taiyi-Download-MIDownloadManager: start framework_f3:7 enqueue = 16054
DownloadManager_Job: frompackage=com.xiaomi.aiservice,
   uri=https://ai-model-cdn-intl.engine.miui.com/ai-taiyi-platform-bucket/deploy/plugin/<uuid>/...
AIResources: installSync Install[framework_f3, 7] result: (..., 0)
DownloadManager: Deleting .../framework_f3/7/plugin-framework-framework_f3-7.taiyi via provider delete
```

1. Fixed destination URI, re-enqueued on every check
2. Existing destination → `generateAvailableFilenameLocked` appends `-1`, `-2`, … (Xunlei-based
   `FileDownloader$DownloadFilenameCreateListener`)
3. The staged file is deleted after a successful install — but not for these resources
4. `wps` is never installed at all (`/data/user_de/0/com.xiaomi.aiservice/taiyi/plugin/` has no
   `wps` directory), so `statisticsResource wps 4 required but not found!` never resolves

## Queued duplicates

```
Download #16598: ocr-ocr_baidu-1.taiyi  destination=4 status=195
   notificationpackage=com.xiaomi.aiservice  uid=10428  allowed_network_types=2 (WIFI only)
```

21 pending rows, all `uid=10428`, all `status=195` (`STATUS_WAITING_FOR_NETWORK`), the same three
resources repeated as `#16585`–`#16598`. `destination=4` (`DESTINATION_FILE_URI`) with
`_data=null` is why the system Downloads app lists them as nameless "Queued" entries.

## What does not work

| Action | Result |
|---|---|
| "Wi-Fi auto update" OFF | keeps downloading (2026-11-22, 11-28) |
| `pm clear com.android.providers.downloads` | clears the queue, recurs |
| `cmd package suspend --user 0 com.xiaomi.aiservice` | still downloaded 36 files / ~360 MB two days later |
| `pm disable-user --user 0 com.xiaomi.aiservice` | rejected by HyperOS (`Cannot disable system packages`) |

## Workaround

Delete only the numbered duplicates (`.taiyi` **and** `.model`), keep the base file:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\cleanup_taiyi.ps1           # dry run
powershell -ExecutionPolicy Bypass -File .\scripts\cleanup_taiyi.ps1 -Execute  # delete
```

On-device: `sh scripts/taiyi_clean.sh list|delete`. Capture evidence **before** deleting with
[`scripts/capture_evidence.ps1`](scripts/capture_evidence.ps1).

## Suggested fix

1. Always delete the staged `.taiyi` after install **and on failure**
2. Reuse or overwrite an existing destination instead of appending `-N`
3. Deduplicate pending requests before enqueueing
4. Cap retries / add backoff for a resource that keeps failing to install
5. Expose a UI to delete or reset a failed AI resource
