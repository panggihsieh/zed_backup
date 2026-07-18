# Zed Backup Portable 操作與程式工作流程

## 1. 使用者畫面流程

```text
啟動 EXE
  ↓
選取 Zed 主程式目錄
  ↓
驗證 zed.exe ──失敗──→ 顯示原因，停用備份／還原
  ↓ 成功
讀取並顯示 Zed 版本
  ↓
┌──────────────┬──────────────┐
│ 建立完整備份 │ 還原備份 ZIP │
└──────────────┴──────────────┘
  ↓                         ↓
備份流程                    還原流程
```

## 2. 主畫面規格

視窗標題：`Zed Backup Portable`

由上到下放置：

1. 說明文字：`請選取目前 Zed 主程式所在資料夾`。
2. 唯讀路徑輸入框。
3. `瀏覽...` 按鈕，開啟原生資料夾選擇器。
4. 偵測結果：`Zed 版本：1.9.0` 或錯誤原因。
5. `建立完整備份` 按鈕。
6. `還原備份 ZIP` 按鈕。
7. 進度列與目前處理檔案摘要。
8. `開啟備份資料夾` 按鈕。

初始狀態下，備份與還原按鈕停用。只有 `zed.exe` 存在且版本讀取成功後才能使用。

## 3. 選取 Zed 目錄工作流程

1. 使用者按下 `瀏覽...`。
2. 使用 `IFileDialog` 並設定 `FOS_PICKFOLDERS | FOS_FORCEFILESYSTEM`。
3. 取得選取目錄的 canonical path。
4. 組合 `{selected_directory}\zed.exe`。
5. 確認它是一般檔案，不接受資料夾或不存在的路徑。
6. 呼叫 Version Information API。
7. 優先讀取 `ProductVersion`，其次使用固定檔案資訊的四段版本。
8. 正規化版本字串。
9. 顯示路徑與版本，啟用操作按鈕。

失敗結果：

| 情況 | 顯示訊息 |
|---|---|
| 找不到 `zed.exe` | `所選資料夾不包含 zed.exe` |
| 無法讀取檔案 | `無法存取 zed.exe，請檢查權限` |
| 無版本資訊 | `無法從 zed.exe 讀取版本` |
| 路徑過長或格式錯誤 | `Zed 主程式路徑無效` |

工具不得為了取得版本而執行所選的 `zed.exe`。

## 4. 輸出檔名工作流程

輸出資料夾：

```text
{tool_directory}\backups\
```

若工具所在位置不可寫入，停止並要求使用者把工具移到可寫入位置；MVP 不增加第二個輸出路徑欄位。

命名步驟：

1. 從 `zed.exe` 取得版本，例如 `1.9.0`。
2. 移除前導文字 `Zed` 及前導 `v`。
3. 將不適合 Windows 檔名的字元替換為 `_`。
4. 取得本機備份時間，例如 `20260718-193045`。
5. 組合暫存檔名：

   ```text
   Zed-v1.9.0-Backup-20260718-193045.zip.partial
   ```

6. 備份與驗證成功後改名為：

   ```text
   Zed-v1.9.0-Backup-20260718-193045.zip
   ```

7. 若最終檔名已存在，不得覆蓋；依序嘗試 `-01`、`-02`，直到取得未使用名稱。

## 5. 備份工作流程

```text
按下「建立完整備份」
  ↓
再次確認 zed.exe 與版本
  ↓
檢查 Zed 是否執行中 ──是──→ 阻止並要求關閉 Zed
  ↓ 否
解析 Roaming／Local AppData 的 Zed 目錄
  ↓
確認輸出位置可寫且不位於來源目錄內
  ↓
建立 .zip.partial
  ↓
串流加入 RoamingZed、LocalZed
  ↓
寫入 manifest.json
  ↓
關閉 ZIP 並重新開啟
  ↓
驗證 entry、CRC、manifest 與危險路徑
  ↓
原子改名為最終 ZIP
  ↓
顯示檔名、容量、耗時及「開啟資料夾」
```

詳細規則：

1. 用 Tool Help API 尋找不分大小寫的 `zed.exe` 程序。
2. 至少 `%APPDATA%\Zed` 必須存在；Local 目錄不存在時可繼續，但 manifest 必須記為 `local_included: false`。
3. 先掃描來源檔案以計算總檔案數與容量，供進度列使用。
4. ZIP entry 只保存相對路徑，不保存磁碟代號。
5. 任一檔案讀取失敗即終止；不產生看似成功但缺檔的備份。
6. 失敗時關閉 ZIP、刪除 `.partial`，保留既有成功備份。
7. UI 執行緒只更新畫面；掃描、壓縮與驗證在單一背景工作執行緒進行。

## 6. ZIP 驗證工作流程

1. 確認檔案可用唯讀方式開啟。
2. 列舉所有 entry。
3. 拒絕絕對路徑、`..`、磁碟代號及 UNC entry。
4. 確認根目錄存在 `manifest.json`。
5. 解析 JSON 並確認 `schema_version == 1`。
6. 確認至少存在 `RoamingZed/`。
7. 將每個檔案完整解壓到 discard stream，讓 ZIP library 驗證 CRC。
8. 對照 manifest 的檔案數與未壓縮容量。
9. 全部成功才允許將 `.partial` 改名或進入還原。

## 7. 還原工作流程

```text
按下「還原備份 ZIP」
  ↓
選取 ZIP
  ↓
完整驗證 ZIP 與 manifest ──失敗──→ 顯示錯誤，不修改資料
  ↓ 成功
顯示備份版本、日期、來源電腦並要求確認
  ↓
確認 Zed 已關閉
  ↓
建立 BeforeRestore 完整備份
  ↓
解壓到系統暫存目錄
  ↓
將目前 Zed 目錄改名為 rollback 目錄
  ↓
把解壓內容移入真正目標
  ↓
成功：清理 rollback／暫存目錄
失敗：反向移除半成品並移回 rollback
```

還原規則：

1. 使用者必須看到備份的 Zed 版本及日期，並勾選確認。
2. 還原位置重新由本機 Known Folders 計算，忽略 manifest 內舊電腦的絕對路徑。
3. 還原前安全備份命名：

   ```text
   Zed-v{current_version}-BeforeRestore-{yyyyMMdd-HHmmss}.zip
   ```

4. 先完整解壓到 `%TEMP%\ZedBackupPortable-{GUID}`，不可直接解壓到正式目錄。
5. 目標與 rollback 目錄必須位於同一父目錄，確保 rename 儘可能為同磁碟操作。
6. Roaming 與 Local 依相反順序回滾。
7. 還原成功後仍保留 BeforeRestore ZIP，方便使用者人工復原。
8. rollback 目錄清理失敗只顯示警告，不得把已成功的還原判定為失敗。

## 8. UI 狀態機

| 狀態 | 可用操作 | 說明 |
|---|---|---|
| `NeedZedDirectory` | 瀏覽 | 尚未選擇有效 Zed |
| `Ready` | 瀏覽、備份、還原、開啟資料夾 | 版本讀取成功 |
| `Scanning` | 取消 | 計算檔案數及容量 |
| `BackingUp` | 取消 | 建立 ZIP |
| `Verifying` | 無 | 驗證 ZIP，不允許中途終止造成誤判 |
| `Restoring` | 無 | 還原及 rollback 區段不可取消 |
| `Succeeded` | 備份、還原、開啟資料夾 | 顯示結果摘要 |
| `Failed` | 重試、瀏覽 | 顯示可操作的錯誤訊息 |

取消備份時只刪除本次 `.partial`；一旦進入正式目錄替換階段，還原操作不得取消。

## 9. 錯誤與記錄

- GUI 顯示簡潔原因與建議動作。
- 詳細記錄寫入工具同層 `logs\ZedBackupPortable-{yyyyMMdd}.log`。
- Log 不記錄檔案內容、API Key 或憑證。
- 路徑可以記錄，README 必須提醒使用者分享 log 前檢查個人資料。
- 每次啟動只保留最近 10 份 log；清理失敗不影響主要功能。

## 10. 異地開發執行順序

1. 建立 CMake Win32 GUI 專案，確認 `/MT` x64 Release 可產生單一 EXE。
2. 完成資料夾選擇與 `zed.exe` 版本讀取。
3. 實作固定命名函式並先寫單元測試。
4. 整合 miniz，完成只讀驗證器後再做寫入器。
5. 完成完整備份及 `.partial` 原子完成流程。
6. 用臨時假 AppData 做整合測試，禁止一開始測試真實 Zed 資料。
7. 完成 BeforeRestore、目錄交換及失敗回滾。
8. 在 Windows 10／11 VM 進行 Unicode、長路徑、權限及磁碟不足測試。
9. 建立 Release ZIP、授權清單及 SHA-256。

每完成一步都先通過對應測試再進下一步，不同時重構 UI 與備份核心。
