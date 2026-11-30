# 麥香行列 McArray 0.6.8（build 25）

適用於 Apple Silicon（M 系列晶片）Mac 的免費行列30輸入法社群試用版。按 Esc 下方的反引號鍵，選「常用符號」，即可輸入 ✓、✔、✗、✘ 或 ✉。

## 下載與安裝

下載 `McArray-0.6.8-mac-arm64.pkg`，開啟安裝程式。完成後請保存工作、登出 macOS，再登入同一個帳號。舊版使用者的個人詞庫、設定及可顯示的常用符號會保留。[下載 Apple Silicon Mac 安裝包](https://github.com/AlanMLTsai/McArray/releases/download/v0.6.8/McArray-0.6.8-mac-arm64.pkg) ／ [安裝步驟](https://github.com/AlanMLTsai/McArray/blob/v0.6.8/docs/INSTALL.md)

App 使用本機完整性簽章。安裝包未使用 Apple Developer ID 簽署，也未經 Apple 公證。若 macOS 提示無法驗證開發者，可對照安裝說明中的系統畫面。

安裝包 SHA-256 為 `0b1015fb7fef8a1d56b030514b724cb04dd813349249f688154b9a3963984a71`。

## 這一版的符號表

- 保留前版新增的 320 個符號。面板及行列鍵碼候選移除 20 個需要額外字型的符號，以及 1 個 Unicode 保留編號。
- 在完成安裝與試打的 Apple M4 Max／macOS 27.2.1 上，15 個分類有 1,290 個符號。「常用符號」全頁共 26 個，每格均可辨認。其他 Mac 會依該機的系統字型篩選。
- 若收藏過已移除的符號，原格留空。其餘收藏仍可用原來的數字鍵選取，字級也會保留。

## 原始碼與驗證

`McArray-0.6.8-source.zip` 包含原始碼及建置工具，`McArray-0.6.8-NOTICES.txt` 收錄來源與授權。安裝包及原始碼壓縮檔各附一份 `.sha256`，`SHA256SUMS.txt` 列出安裝包、原始碼壓縮檔與授權說明的檢查碼。[建置說明](https://github.com/AlanMLTsai/McArray/blob/v0.6.8/docs/BUILDING.md) ／ [測試範圍](https://github.com/AlanMLTsai/McArray/blob/v0.6.8/docs/TESTING.md) ／ [資料來源與致謝](https://github.com/AlanMLTsai/McArray/blob/v0.6.8/docs/THIRD_PARTY.md)
