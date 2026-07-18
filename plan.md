# Zed Backup Portable C++ EXE 開發計畫

## 1. 目標

將目前的 PowerShell 備份／還原流程改寫成 Windows 10／11 可攜式 C++ GUI 工具。最終交付物為單一免安裝 `ZedBackupPortable.exe`，不要求使用者安裝 PowerShell 模組、.NET Runtime 或 Visual C++ Runtime。

第一個畫面只要求使用者選取「目前 Zed 主程式目錄」。選取成功後，工具確認該目錄直接包含 `zed.exe`，讀取 Zed 版本，接著開放備份與還原操作。

## 2. 已確認的產品決策

| 項目 | 決策 |
|---|---|
| 支援系統 | Windows 10 x64、Windows 11 x64 |
| 發布形式 | 單一免安裝 EXE，使用 `/MT` 靜態連結 MSVC Runtime |
| UI | 原生 Win32 API，不引入 Qt、Electron 或 .NET |
| 第一個輸入 | 選取直接包含 `zed.exe` 的 Zed 主程式目錄 |
| 版本來源 | `zed.exe` 的 Windows Version Resource |
| 備份內容 | `%APPDATA%\Zed`、`%LOCALAPPDATA%\Zed`、`manifest.json` |
| 是否備份 Zed 安裝檔 | 否；所選主程式目錄只用於驗證 Zed 與取得版本 |
| 預設輸出位置 | `ZedBackupPortable.exe` 同層的 `backups\` |
| ZIP 命名 | `Zed-v{version}-Backup-{yyyyMMdd-HHmmss}.zip` |
| ZIP 寫入策略 | 先寫入 `.partial`，驗證成功後原子改名為 `.zip` |
| 還原安全性 | 還原前自動建立 `BeforeRestore` 完整備份，失敗時回滾 |
| 權限 | 一般使用者權限；不要求系統管理員 |
| 字元支援 | 全程使用 Unicode／寬字元 Win32 API |

檔名範例：

```text
Zed-v1.9.0-Backup-20260718-193045.zip
```

版本字串只允許英數字、`.`、`-`、`_`；其他字元轉為 `_`。時間使用本機時間，24 小時制，精確到秒，避免同一天多次備份互相覆蓋。

## 3. 範圍

### 3.1 MVP 必須完成

- 原生資料夾選擇器，選取 Zed 主程式目錄。
- 驗證選取目錄直接包含 `zed.exe`。
- 從 `zed.exe` 讀取並顯示產品版本或檔案版本。
- 偵測 `zed.exe` 是否仍在執行；執行中禁止備份及還原。
- 建立完整 ZIP，包含 Roaming 與 Local Zed 資料。
- 寫入版本化 `manifest.json`。
- 重新開啟 ZIP、讀取全部檔案並完成 CRC／內容驗證。
- 選擇既有 ZIP 並執行安全還原。
- 還原前建立安全備份，還原失敗時復原原本目錄。
- 顯示進度、成功位置及可理解的錯誤訊息。
- 提供「開啟備份資料夾」按鈕。

### 3.2 MVP 不處理

- 不備份 Zed 安裝目錄本身。
- 不匯出 Windows Credential Manager、API Key 或 OAuth 憑證。
- 不備份 `.gemini`、`.codex` 或其他 Agent 的獨立使用者資料。
- 不備份各專案的 `.zed`、`AGENTS.md` 或原始碼。
- 不提供雲端同步、排程備份、自動更新或多語系系統。
- 不繞過被其他程序鎖定的檔案，也不使用 Volume Shadow Copy。

若未來要加入上述功能，應另開版本規格，不混入第一版。

## 4. 技術方案

### 4.1 建置工具

- C++20
- Visual Studio 2022 Build Tools 或 Visual Studio 2022
- CMake 3.25 以上
- Windows SDK 10.0.19041 以上
- x64 Release，MSVC `/MT`

建置結果只發布 Release EXE、授權文件與 SHA-256，不發布 PDB。

### 4.2 Windows API

| 功能 | API |
|---|---|
| 資料夾選擇 | `IFileDialog` + `FOS_PICKFOLDERS` |
| ZIP 檔選擇 | `IFileOpenDialog`，限制 `*.zip` |
| 版本讀取 | `GetFileVersionInfoSizeW`、`GetFileVersionInfoW`、`VerQueryValueW` |
| 執行程序檢查 | Tool Help API：`CreateToolhelp32Snapshot`、`Process32FirstW`、`Process32NextW` |
| AppData 路徑 | `SHGetKnownFolderPath`，使用 `FOLDERID_RoamingAppData` 與 `FOLDERID_LocalAppData` |
| EXE 所在目錄 | `GetModuleFileNameW` |
| 開啟輸出資料夾 | `ShellExecuteW` |
| 暫存目錄 | `GetTempPath2W`，不可用時退回 `GetTempPathW` |

### 4.3 ZIP 實作

使用 `miniz` 原始碼直接編入專案，以維持單一 EXE。第三方授權文字必須隨發布包提供。禁止呼叫 PowerShell、`tar.exe` 或 Explorer Shell ZIP COM，避免環境差異與無頭失敗。

ZIP 固定結構：

```text
manifest.json
RoamingZed/
  settings.json
  keymap.json
  ...
LocalZed/
  extensions/
  ...
```

ZIP entry 一律使用 `/`。還原前拒絕以下項目：

- 絕對路徑。
- 含 `..` 路徑片段。
- 磁碟代號或 UNC 路徑。
- `manifest.json` 不存在或 schema 不支援。

### 4.4 Manifest 最小格式

```json
{
  "schema_version": 1,
  "tool_version": "1.0.0",
  "created_at_local": "2026-07-18T19:30:45+08:00",
  "created_at_utc": "2026-07-18T11:30:45Z",
  "computer_name": "DESKTOP-EXAMPLE",
  "windows_version": "10.0.26100",
  "zed_version": "1.9.0",
  "zed_executable": "C:\\Program Files\\Zed\\zed.exe",
  "backup_mode": "full",
  "roaming_included": true,
  "local_included": true,
  "file_count": 1234,
  "uncompressed_bytes": 987654321
}
```

Manifest 中的原始路徑只作資訊顯示；還原位置必須重新由目前 Windows Known Folders 計算，禁止直接採用備份電腦的路徑。

## 5. 最小原始碼結構

```text
zed-backup-portable/
  CMakeLists.txt
  LICENSES/
    miniz.txt
  third_party/
    miniz/
  src/
    main.cpp
    app_window.cpp
    app_window.h
    zed_info.cpp
    zed_info.h
    backup_engine.cpp
    backup_engine.h
    zip_archive.cpp
    zip_archive.h
  resources/
    app.rc
    app.manifest
  tests/
    integration_tests.cpp
  plan.md
  workflow.md
```

維持以上少量模組即可。不要為第一版建立外掛系統、依賴注入框架或通用工作流程引擎。

## 6. 實作階段與驗收

### 階段一：GUI、Zed 選取與版本讀取

- 建立 Win32 視窗及資料夾選擇器。
- 驗證 `zed.exe`。
- 顯示 Zed 版本。
- 若 Zed 執行中，顯示阻擋訊息。

驗收：Windows 10／11 選到正確目錄時顯示版本；選錯目錄或版本讀取失敗時按鈕保持停用。

### 階段二：完整備份

- 取得兩個 AppData 來源目錄。
- 以背景執行緒串流加入 ZIP。
- 產生 manifest、`.partial` 與最終 ZIP。
- 驗證 ZIP 並顯示結果。

驗收：輸出名稱符合規格；ZIP 可完整解壓；空目錄、隱藏檔、Unicode 檔名與長路徑均正確處理；操作期間 UI 不凍結。

### 階段三：安全還原

- 選取 ZIP、驗證結構及版本。
- 建立還原前安全備份。
- 解壓到暫存目錄。
- 以同磁碟 rename／swap 替換目標目錄。
- 失敗時反向回滾。

驗收：成功時備份內容完全取代舊內容；舊的多餘檔案不殘留；任一步驟故意失敗時原始資料仍可用。

### 階段四：可攜發布

- Release x64 `/MT` 建置。
- 在未安裝 Visual Studio Runtime 的乾淨 Windows 10／11 VM 測試。
- 產生 ZIP 發布包及 SHA-256。

驗收：從任意可寫入資料夾直接啟動，不需安裝、不要求管理員、不產生專案外的永久設定。

## 7. 必測案例

1. 選取正確 Zed 目錄並成功讀取版本。
2. 選取不含 `zed.exe` 的目錄。
3. `zed.exe` 沒有可讀取的 Version Resource。
4. Zed 執行中嘗試備份或還原。
5. Roaming、Local 其中一個目錄不存在。
6. 包含中文、空白、emoji、隱藏檔及唯讀檔。
7. 同一秒檔名碰撞時不可覆蓋既有 ZIP，應加序號或回報。
8. 磁碟空間不足及輸出資料夾不可寫入。
9. 損毀 ZIP、缺少 manifest、未知 schema。
10. 含 Zip Slip 路徑的惡意 ZIP。
11. 還原途中注入複製失敗並確認回滾。
12. 工具位於中文及長路徑時仍可運作。

## 8. 完成定義

- 所有 MVP 功能完成且必測案例通過。
- Release EXE 在乾淨 Windows 10 x64、Windows 11 x64 測試成功。
- 輸出 ZIP 名稱包含從 `zed.exe` 讀取的版本及備份日期時間。
- 備份及還原不會在 Zed 執行中啟動。
- 還原前一定建立安全備份，失敗時不遺失原始 Zed 資料。
- 發布包包含 EXE、README、第三方授權及 SHA-256。

## 9. 開發前唯一待確認項目

目前規格將 Zed 主程式目錄視為「版本偵測來源」，不把主程式本身放入 ZIP。如果需求其實是製作「連 Zed 安裝檔也一起備份的完整可攜包」，必須在開始寫 C++ 前修改 ZIP 範圍與還原策略。
