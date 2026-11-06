# 致謝、來源與授權範圍

麥香行列（McArray）是獨立維護的專案。中文名稱取「麥」與「香」呼應小麥注音及香草輸入法的貢獻；英文名稱的 Mc 呼應 McBopomofo，Array 表示行列輸入法。本專案未宣稱由其團隊發行、共同維護或背書。

## 程式

| 來源 | 本版用途 | 原授權及保存位置 |
| --- | --- | --- |
| OpenVanilla，提交 `a00488634ae723d3a379e158f278966948976ef1` | macOS 輸入法架構、候選介面、偏好設定與行列相容行為參考 | 專案 MIT；部分保留檔案為 BSD-3-Clause。原檔標頭、`licenses/OpenVanilla-LICENSE.txt`、`licenses/OpenVanilla-AUTHORS.txt`、`ime/ThirdPartyNotices.txt`。 |
| McBopomofo，提交 `18e2060dd5d0b511753ad79a8fe0d112e944f1af` | 注音查字的單字讀音與排序資料；另有 SystemCharacterInfo 元件 | MIT；`ime/LookupData/NOTICE.txt` 與 `ime/ThirdPartyNotices.txt`。 |
| SQLite.swift 0.17.0，提交 `4114679379eeb4538638f49ec14e1854dd9cf73c` | 既有字元資訊元件的相依套件 | MIT；`ime/ThirdPartyNotices.txt`。由 Swift Package Manager 依鎖定版本取得。 |
| Rust 1.99.1 標準函式庫 | 編譯進 App 的 Rust 執行功能 | 各組件原授權保存於 `ime/RustStandardLibraryNotices.html`，並隨 App 提供。 |

OpenVanilla：[原始碼](https://github.com/openvanilla/openvanilla/tree/a00488634ae723d3a379e158f278966948976ef1)／[專案授權](https://github.com/openvanilla/openvanilla/blob/a00488634ae723d3a379e158f278966948976ef1/LICENSE.txt)。

McBopomofo：[原始碼](https://github.com/openvanilla/McBopomofo/tree/18e2060dd5d0b511753ad79a8fe0d112e944f1af)／[授權](https://github.com/openvanilla/McBopomofo/blob/18e2060dd5d0b511753ad79a8fe0d112e944f1af/LICENSE.txt)。

## 碼表與詞庫

本版保留既有碼表的原始內容、來源註記與排序，不將資料重新標成 MIT。

| 檔案 | 來源說明 |
| --- | --- |
| `array30.cin` | 來自上述固定版本 OpenVanilla；檔頭標示行列30 v2026-1.02、2026-04-07，原維護來源為 [gontera/array30](https://github.com/gontera/array30)。 |
| `array-shortcode.cin` | OpenVanilla 保留的行列簡碼表，原檔記載由行列科技的 `arrayhw.txt` 轉換及後續修訂。 |
| `array-special.cin` | 老刀（gontera）依行列官方 V201509 編製的特別碼表，原檔保留對廖明德先生的致謝。 |
| `array-phrase.cin` | 原來源為 gontera/array30 的 2021-07-25 詞庫。維護者 README 記載廖明德先生同意無償供第三方行列輸入法採用。 |
| `associated-phrases.cin` | 保留自固定提交的 OpenVanilla 聯想詞表。 |
| `phonetic.cin` | 由上述 McBopomofo 的 `BPMFBase.txt` 與 `phrase.occ` 單字資料生成；來源雜湊、列數及排序規則見 `ime/LookupData/SOURCES.json`。未包含其整套詞句模型或私人學習資料。 |

各資料檔的逐檔 SHA-256 列於 `SOURCE_MANIFEST.json`。一般碼、簡碼、特別碼及聯想詞表沒有在這些檔案中另列統一的標準授權名稱；本專案保留其來源聲明，沒有替資料擁有人另作授權。公開發行前，維護者應完成此部分的再散布條件確認。

行列詞庫的公開說明可見 [碼表維護者 README](https://github.com/gontera/array30#readme)。碼表名稱與資料版本不因產品改名而更動。

## 本專案新增內容

根目錄 `LICENSE` 的 MIT 條款適用於本專案有權授權的新增程式、建置腳本與文件。第三方既有權利、BSD 的禁止冒用背書條件及各資料來源聲明繼續適用。

圖示由程式使用 macOS 系統字型繪製「行」字；不散布字型檔案。本公開專案不包含 ARCAI、Windows 安裝媒體或教學系統素材。
