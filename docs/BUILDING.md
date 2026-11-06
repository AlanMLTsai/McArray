# 自行建置麥香行列

以下指令從公開原始碼的根目錄執行。產物與快取留在這份來源的 `_tmp/`，安裝包放 `dist/`。腳本不會安裝或切換輸入法。

## 前置條件

- Apple Silicon Mac。
- 完整 Xcode；目前驗證環境為 macOS 27.2、Xcode 27.2（27B52）。
- Python 3.10 或更新版本。
- 透過 rustup 安裝的 Rust **1.99.1**，包含該版本的標準函式庫授權文件。
- 首次建置須能下載鎖定版本的 SQLite.swift **0.17.0**。唯一 Swift 遠端相依版本記錄於 `ime/Package.resolved`；Rust 核心沒有外部 crate 相依。

腳本不會自動安裝 Xcode、Rust 或其他工具。Rust 自動下載關閉；缺少工具時會停止並顯示原因。

## 建置 App

```sh
python3 -B scripts/build.py
```

完成後 App 位於 `_tmp/ime/DerivedData/Build/Products/Release/Array30RustTrial.app`。內部檔名沿用舊版，以保留既有安裝、偏好設定及詞庫相容性；畫面名稱為「麥香行列」。

本機使用 ad-hoc 簽章檢查檔案完整性，沒有 Apple Developer ID，也沒有公證。Xcode 可能登錄剛建好的 App，腳本會在建置後取消**這個建置路徑**的登錄，避免影響正式安裝版。

圖示由 `scripts/generate_icons.swift` 使用系統字型繪製。來源只包含資產描述與繪圖程式，不需要另外下載圖片。

## 執行測試

```sh
python3 -B scripts/test.py
```

測試涵蓋 Rust 核心與原生程式橋接介面，使用合成詞庫與專案內暫存資料。這些測試不會讀取正式個人詞庫，也不能代替真實 App、硬體鍵盤與其他 macOS 版本的驗收。

## 產生安裝包

```sh
python3 -B scripts/package.py
```

完成後為 `dist/McArray-0.6.5-mac-arm64.pkg`，旁邊有 SHA-256 檢查碼。腳本會解包核對版本、識別碼、字表、檔案內容與權限。封裝完成不表示已安裝；安裝請依 [安裝說明](INSTALL.md)手動執行。

## 原始碼與版本

- `ime/Source/`：macOS 介面及輸入法控制。
- `ime/Packages/`：沿用的共用元件，以及連接 Rust 的原生程式。
- `ime/rust-core/`、`ime/rust-bridge/`：輸入核心及與 macOS 原生程式的連接介面。
- `ime/DataTables/`、`ime/LookupData/`：隨版本固定的行列與注音資料。
- `release.json`：發行名稱、版本與既有安裝識別碼。
- `SOURCE_MANIFEST.json`：交付時逐檔 SHA-256 與上游版本；修改程式後檢查碼自然會不同。

公開來源已包含建置所需的程式與資料，不需要原作者的私有工作目錄或母專案。修改產品時，須同步維護 `release.json`、App 的版本與名稱，以及發行說明；不要任意更動安裝識別碼或個人資料位置。
