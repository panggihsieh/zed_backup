# Zed Windows 完整備份與還原工具

適用於 Windows 10、Windows 11，以及系統內建的 Windows PowerShell 5.1。工具不需要系統管理員權限，也不需要安裝額外模組。

核心腳本與啟動器刻意使用英文介面，避免 Windows PowerShell 5.1 在不同系統語系下將無 BOM 的 UTF-8 腳本誤判為 ANSI；本文件提供完整繁體中文說明。

## 最簡單的使用方法

1. 完全關閉 Zed。
2. 雙擊 `Run-Zed-Backup-Restore.cmd`。
3. 從選單選擇備份、驗證或還原。

預設備份位置是：

```text
文件\Zed Backups
```

## 備份模式

| 模式 | 內容 | 用途 |
|---|---|---|
| 僅設定 | `%APPDATA%\Zed` | 保存 `settings.json`、`keymap.json`、`tasks.json`、`AGENTS.md`、snippets 和自訂 themes 等 |
| 完整備份 | `%APPDATA%\Zed`、`%LOCALAPPDATA%\Zed` | 另保存擴充套件、External Agents、工作區資料庫及本機狀態等 |

每個 ZIP 都包含 `manifest.json`，記錄備份模式、時間、來源電腦、Windows 版本、檔案數與容量。備份完成後會自動讀取整個 ZIP，確認壓縮檔可正常解壓。

## 還原安全機制

- Zed 執行中會拒絕備份或還原，避免複製到使用中的資料庫。
- 還原前會驗證 ZIP 與 `manifest.json`。
- 必須輸入大寫 `RESTORE` 才會繼續。
- 覆蓋前會將目前狀態另存為 `Before-Restore-*.zip`。
- 若複製過程失敗，腳本會嘗試把原本目錄移回去。

## 命令列使用方式

完整備份：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Zed-Backup-Restore.ps1 -Action Backup -Mode Full
```

僅備份設定：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Zed-Backup-Restore.ps1 -Action Backup -Mode Config
```

指定備份位置：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Zed-Backup-Restore.ps1 -Action Backup -Mode Full -BackupDirectory "D:\Backups\Zed"
```

驗證 ZIP：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Zed-Backup-Restore.ps1 -Action Verify -Archive "D:\Backups\Zed\Zed-Backup-Full-20260718-120000.zip"
```

還原 ZIP：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Zed-Backup-Restore.ps1 -Action Restore -Archive "D:\Backups\Zed\Zed-Backup-Full-20260718-120000.zip"
```

在可信任的無人值守環境中，可於還原命令加上 `-Yes` 跳過輸入 `RESTORE`；一般使用不建議跳過確認。

## 自我測試

開發或修改腳本後，可執行隔離測試。測試只會使用 Windows 暫存目錄，不會接觸真正的 Zed 資料：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Test-Zed-Backup-Restore.ps1
```

## 不包含的資料

「完整」是指 Zed 自己的兩個 Windows 資料目錄，不包含下列外部資料：

- Windows Credential Manager 中的 API Key 與 OAuth 憑證。
- Gemini CLI 的使用者設定及登入資料，例如使用者目錄下的 `.gemini`。
- Codex 的使用者設定及登入資料，例如使用者目錄下的 `.codex`。
- 各專案自己的 `.zed`、`AGENTS.md` 和原始碼。

基於安全性與不同工具的相容性，這些資料應分別備份；在新電腦還原後，API Provider 與 External Agent 可能需要重新登入。

## C++ Portable EXE 開發規格

下一階段預計將本工具改寫為 Windows 10／11 原生 C++ Portable EXE：

- [plan.md](plan.md)：產品範圍、技術選型、專案結構與驗收條件。
- [workflow.md](workflow.md)：使用者畫面、版本偵測、ZIP 命名、備份及安全還原流程。
