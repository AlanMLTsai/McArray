# 麥香行列 McArray 0.6.6（build 23）

這是麥香行列預備提供的社群試用版本，GitHub Release 尚未發布。本版更新 Gontera Yeh（gontera／刀兄）的 v2026-1.11 鍵碼表，並補上開發緣起、名稱由來及致謝。

## 下載

- `McArray-0.6.6-mac-arm64.pkg`：Apple Silicon Mac 安裝包。
- `McArray-0.6.6-mac-arm64.pkg.sha256`：對應檔案檢查碼。
- `McArray-0.6.6-source.zip`：可獨立建置的原始碼，含新版鍵碼表、README 與來源授權。
- `McArray-0.6.6-source.zip.sha256`：原始碼壓縮檔檢查碼。
- `McArray-0.6.6-NOTICES.txt`：隨版本提供的來源與授權說明。
- `SHA256SUMS.txt`：安裝包、原始碼壓縮檔與授權說明的 SHA-256。

安裝包 SHA-256：

```text
285e6934caba725b665a303a608443649f27648d8770f667171cf78c43affb29
```

請先閱讀 [安裝與更新](https://github.com/AlanMLTsai/McArray/blob/main/docs/INSTALL.md)。既有 Rust 版使用者可直接更新，設定、個人詞庫與常用符號沿用；安裝後請保存工作、登出 macOS 再登入。

## 本版重點

- 採用 v2026-1.11（2026-10-14）一般鍵碼表，加入「𫠞」（U+2B81E）與「㇯」（U+31EF）。
- 符號面板共 991 個不同符號，新增符號可輸入及收藏；本機缺字時會顯示字元編號。
- 簡碼及特別碼已與上游核對相同，詞庫、聯想詞及注音查字資料沿用原版本。
- 保留行列查碼、候選提示、個人詞庫、批次匯入、符號分類、十格常用符號及日期時間等功能。
- 本專案獨立維護，感謝 OpenVanilla、小麥注音、廖明德先生與行列碼表維護者的貢獻。

## 使用範圍

本版僅提供 Apple Silicon Mac 安裝包。App 使用本機完整性簽章；安裝包未使用 Apple Developer ID 簽署，亦未經 Apple 公證。首次下載可能出現系統提示，請依安裝說明處理。

目前已驗證的環境與尚待回報項目見 [驗證範圍](https://github.com/AlanMLTsai/McArray/blob/main/docs/TESTING.md)。已知限制列於專案首頁；回報問題請附版本、macOS、使用的 App 與可重現步驟。

## 來源與授權

碼表採行列公開授權與維護者的公開使用聲明；聯想詞源自小麥注音並保留 MIT 原文。完整來源、版本與適用範圍見 [致謝與第三方資料](https://github.com/AlanMLTsai/McArray/blob/main/docs/THIRD_PARTY.md)。
