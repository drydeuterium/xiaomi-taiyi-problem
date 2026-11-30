# HyperOS: AI リソース「.taiyi」が無限に増え続ける問題

**日本語**（English follows below）

**状況**: 2026-11-15 に Xiaomi 日本カスタマーサービスへ報告済み。受付番号 `X26111541474`。
返答は「キャリアモデルなので販売元へ」。修正はまだ出ていない。純正・未 root の端末で再現する。

| 項目 | 内容 |
|---|---|
| 機種 | Xiaomi 14T Pro（`A402XM` / `rothko_jp`、SoftBank の日本向けキャリアモデル） |
| OS | HyperOS `OS3.0.4.0.WNNJPSB` / Android 16（SDK 36） |
| ダウンロードを登録するアプリ | `com.xiaomi.aiservice` `3.1.7_65de523_260111_exp`（310067） |
| 別名を付けて保存するアプリ | `com.android.providers.downloads` `25.02.07.109` |
| これまでに削除した量 | 約 13 GB |

## 何が起きているか

`com.xiaomi.aiservice`（Taiyi フレームワーク）が、毎回同じファイル名で Android の
`DownloadManager` にダウンロードを登録する。保存先にすでにファイルがあると、HyperOS の
DownloadProvider は上書きもせず、エラーも出さずに `-1`、`-2` と別名を付けて保存する。

本来はインストールが終わった時点で一時ファイルを消す作りになっている。ところが
`tag` / `wps` / `ai_search` / `ocr_baidu` ではこの削除が行われないため、再試行のたびに
複製が増えていく。

設定の「Wi-Fi で自動アップデート」を OFF にしても止まらない。削除やリセットの手段も
UI にはない。

## どこにたまるか

```
/sdcard/Android/data/com.xiaomi.aiservice/files/download/taiyi/plugin/<リソース>/<バージョン>/
```

アプリ専用の領域なので、ふつうのファイル管理アプリからは見えない。`find /sdcard` も
`Android/data` の中までは探さない。

## 実測

| 日付 | ディレクトリ | 個数 | 容量 |
|---|---|---|---|
| 2026-09-30 | `plugin/tag/7/` | 81（最大 `tag_new-162.taiyi`） | 5.9 GB |
| 2026-09-30 | `plugin/tag/5/` | 176（最大 `tag2-316.taiyi`） | 4.9 GB |
| 2026-11-15 | `plugin/wps/4/` | 56（`-1-1` 〜 `-1-55`） | 851 MB |
| 2026-11-15 | `plugin/ai_search_mtk/7/` | 106（`-3-1` 〜 `-3-105`） | 1.3 MB |
| 2026-11-22 | `plugin/ocr_plugin_baidu/3/` | 30 | 557 MB |
| 2026-11-22 | `model/ocr_model_baidu/2/` | 30（`…-1.taiyi-N.model`） | 341 MB |
| 2026-11-28 | `plugin/ocr_plugin_baidu/3/` ほか | 36（停止操作の後に増えた分） | 360 MB |

- 同じディレクトリの複製は、すべてバイト単位で同じ（78,552,271 B のファイルは `md5 27605b3a…`）
- 78 MB の複製が 2 分間に 100 個以上できた例がある
- 増加が集中した日: 08-07/08/18/22/24/26/28/29/30/31、09-07/10/19/20/24、10-19/24/30、11-22/28
- `.taiyi` だけでなく `.model` も同じ扱いを受ける（`…-1.taiyi-19.model`、11.9 MB など）

## 原因（logcat で確認）

```
Taiyi-Service(aiservice:main)-AIConfigurations: statisticsResource framework_f3 7 required but not found!
Taiyi-Download-TaiyiDownloader: downloadFileInner start:
   DownloadFile(id=framework_f3:7, name=plugin-framework-framework_f3-7.taiyi, ...)
Taiyi-Download-MIDownloadManager: start framework_f3:7 enqueue = 16054
DownloadManager_Job: use xunlei (false) , id=16054,tid=260 frompackage=com.xiaomi.aiservice,
   uri=https://ai-model-cdn-intl.engine.miui.com/ai-taiyi-platform-bucket/deploy/plugin/<uuid>/...
DownloadManager: Deleting .../framework_f3/7/plugin-framework-framework_f3-7.taiyi via provider delete
```

1. `com.xiaomi.aiservice` が、保存先を固定したまま `DownloadManager.enqueue()` を何度も呼ぶ
2. 保存先がすでにあると、DownloadProvider が
   `generateAvailableFilenameLocked` / `isFilenameAvailableLocked`（Xunlei 系の
   `FileDownloader$DownloadFilenameCreateListener`）で別名を作る
3. 正常な場合は `installSync` の直後に一時ファイルを消している（`framework_f3` で確認）
4. `tag` / `wps` / `ai_search` / `ocr_baidu` では、この削除が実行されない
5. `wps` はインストールそのものが終わっていない（`/data/user_de/0/com.xiaomi.aiservice/taiyi/plugin/`
   に `wps` のディレクトリがない）。そのため `statisticsResource wps 4 required but not found!` が
   消えず、ダウンロードが繰り返される

抜粋: [`evidence/log-excerpt.txt`](evidence/log-excerpt.txt)

## 待ち行列にたまる重複

アプリは、同じリソースのダウンロードがすでに待っているかを確認しない。Wi-Fi につながって
いない間に `checkDownloadAll` が動くたびに `DownloadManager` の行が増え、Wi-Fi につながった
瞬間に一斉に走る。

```
Download #16598: ocr-ocr_baidu-1.taiyi  destination=4 status=195
   notificationpackage=com.xiaomi.aiservice  uid=10428  allowed_network_types=2 (Wi-Fi のみ)
Download #16597: source_generalocr-1.taiyi.model  uid=10428
Download #16596: ...aisearch_qnn-3.taiyi          uid=10428
```

- 待ち状態が 21 件、すべて `uid=10428`、すべて `status=195`（`STATUS_WAITING_FOR_NETWORK`）
- `destination=4`（`DESTINATION_FILE_URI`）で `_data=null` のため、システムの「ダウンロード」
  アプリには名前のない「キューに登録済み」として並ぶ
- 同じ 3 つのリソースが `#16585` 〜 `#16598` まで重複して登録されていた

抜粋: [`evidence/2026-11-26-queued-downloads.txt`](evidence/2026-11-26-queued-downloads.txt)

## 止められなかったこと

| 操作 | 結果 |
|---|---|
| 設定「モデルを管理」→「Wi-Fi で自動アップデート」を OFF | 止まらない（11-22、11-28 にも増加） |
| `adb shell pm clear com.android.providers.downloads` | 待ち行列は消せた。再発は続く |
| `adb shell cmd package suspend --user 0 com.xiaomi.aiservice` | 止まらない（11-28 に 36 個 / 約 360 MB 増加） |
| `adb shell pm disable-user --user 0 com.xiaomi.aiservice` | HyperOS に拒否される（`Cannot disable system packages`） |

shell 権限では `content://downloads/all_downloads` を削除できない（`ACCESS_ALL_DOWNLOADS` が必要）。

## 影響

- ストレージを消費する（1 回の症状で最大 11.7 GB、累計で約 13 GB）
- 同じ 78 MB を取り直し続けるため、通信量とバッテリーを無駄に使う
- 原因が分かりにくく、初期化を勧められる事例につながる

## 回避策

連番の複製だけを消す（基準名は残す。基準名がなく 2 件以上ある群は全部消す）。
`.taiyi` と `.model` の両方が対象。

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\cleanup_taiyi.ps1           # 事前確認
powershell -ExecutionPolicy Bypass -File .\scripts\cleanup_taiyi.ps1 -Execute  # 削除
```

端末内（toybox sh）版: [`scripts/taiyi_clean.sh`](scripts/taiyi_clean.sh) —
`sh taiyi_clean.sh list|delete`

証拠を残すには [`scripts/capture_evidence.ps1`](scripts/capture_evidence.ps1) を削除前に実行する。

## 修正してほしいこと（Xiaomi 向け）

1. インストールが終わったら、**失敗した場合も**一時ファイルの `.taiyi` を消す
2. 保存先にファイルがあれば、取り直さずに再利用するか上書きする
3. 待ち行列に入れる前に、同じリソースがすでに待っていないか確認する
4. インストールに失敗するリソースは、再試行の回数に上限を設けて間隔を空ける
5. 失敗したリソースをユーザーが消したりリセットしたりできる UI を用意する

## 経緯

- 2026-08 上旬〜 断続的に発生
- 2026-09-30 原因を特定し、約 11 GB を削除
- 2026-11-15 Xiaomi 日本窓口へ報告（受付番号 `X26111541474`）。「販売元へ」との返答
- 2026-11-22 別のリソースで再発（`ocr_baidu`、`.model`）
- 2026-11-26 待ち行列 21 件を確認。設定 OFF・待ち行列の削除・suspend を実施
- 2026-11-28 suspend の後も 36 個 / 約 360 MB 増加
- 2026-11-30 再度削除（累計約 13 GB）。SoftBank 店頭で技術窓口への取り次ぎを依頼

## リポジトリの構成

```
docs/      概要スライド（PDF）、詳細レポート（PDF）、表紙（PNG）、調査記録、報告文、Xiaomi の返答
evidence/  ls -la の実出力、logcat 抜粋、待ち行列、UI ダンプ、画面キャプチャ、dumpsys
scripts/   証拠保全、重複削除（PowerShell / sh）、常駐ガード
outreach/  Xiaomi / SoftBank / Xiaomi Community / X 向けの送付文
```

Xiaomi のバイナリ（APK / DEX / モデル）は入れていない。テキストの証拠と自作スクリプトのみ。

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
