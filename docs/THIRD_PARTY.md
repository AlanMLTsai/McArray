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

McArray 0.6.8 以 Gontera Yeh（gontera／刀兄）維護的行列30一般鍵碼表 **v2026-1.11（2026-10-14）** 為基礎。Mac 版從一般鍵碼表移除 21 筆符號，簡碼、特別碼與其他詞庫沿用。各份資料保留原有授權與來源註記。

| 檔案 | 來源說明 |
| --- | --- |
| `array30.cin` | 上游為 Gontera Yeh（gontera／刀兄）的 v2026-1.11，提交 `2e447f26079ddfea638d472e8faadefa953b7d64`。Mac 版略去 20 個缺字符號及 1 個 Unicode 保留編號，其餘候選保留原來的順序。[上游原表](https://github.com/gontera/array30/blob/2e447f26079ddfea638d472e8faadefa953b7d64/OpenVanilla/array30-OpenVanilla-big.cin) ／ [移除清單](../ime/SymbolData/macos-exclusions.json) |
| `array-shortcode.cin` | 原檔記載由行列科技的 `arrayhw.txt` 轉換及後續修訂；已核對與上述 gontera 固定提交的簡碼表逐位元組相同，本次無須更換。 |
| `array-special.cin` | Gontera Yeh（gontera／刀兄）依行列官方 V201509 編製，保留對廖明德先生的致謝；已核對與上述固定提交相同，本次無須更換。 |
| `array-phrase.cin` | 原來源為 gontera/array30 的 2021-07-25 詞庫。維護者 README 記載廖明德先生同意無償供第三方行列輸入法採用。 |
| `associated-phrases.cin` | OpenVanilla 於 `3575f31d53f1b48a06620422df38481054334374` 由 McBopomofo `969bc7fb3686e1519489b7fb558f2d6b0e839410` 的 `Source/Data/phrase.occ` 產生；適用該來源的 MIT，原授權另存於 [McBopomofo 聯想詞授權](licenses/McBopomofo-AssociatedPhrases-LICENSE.txt)。 |
| `phonetic.cin` | 由上述 McBopomofo 的 `BPMFBase.txt` 與 `phrase.occ` 單字資料生成；來源雜湊、列數及排序規則見 `ime/LookupData/SOURCES.json`。未包含其整套詞句模型或私人學習資料。 |

上游一般鍵碼表的 SHA-256 為 `9231ba863cb7d499ee4b49981967fa6193e2c07d9087dee0b81c253b706167b6`。本版隨附的 `array30.cin` 為 `92e8e80fd3dbefb1a5e5f19d259d33cc81c37a3969f377bd354d58dc26ce57cb`。各檔雜湊可由來源清單核對。[鍵碼表來源](../ime/DataTables/SOURCES.json) ／ [發行檔案清單](../SOURCE_MANIFEST.json)

0.6.6 採用上游新增的 `pjki → 𫠞`（U+2B81E）與 `hg8 → ㇯`（U+31EF）。0.6.8 保留前者，將 U+31EF 列入 Mac 版移除清單。[維護者更新說明](https://github.com/gontera/array30/blob/2e447f26079ddfea638d472e8faadefa953b7d64/OpenVanilla/README.md)

符號面板新增的 320 個符號依 Unicode 18.0.0 字元資料選取，資料的授權隨原始碼和 App 提供。[入選符號](../ime/SymbolData/priority-20261129.json) ／ [Unicode License](../ime/SymbolData/Unicode-LICENSE.txt)

### 行列對照表與詞庫

廖明德先生的 [Array Input Method Public License](https://www.array.com.tw/company/array_license.pdf)（2013-07-05 修訂）涵蓋行列輸入法的設計、對照表及相關資料，允許免費重製、修改及散布；不必另外索取授權書。若發行者提供支援或保證，須自行承擔責任。[官網資料庫](https://www.array.com.tw/BOX/BOX5.htm)也明載方法與對照表可免費納入各中文系統。

碼表維護者的 [README](https://github.com/gontera/array30/blob/2e447f26079ddfea638d472e8faadefa953b7d64/README.md)說明提供資料供其他輸入法移植，並記載詞庫獲廖明德先生同意供第三方無償採用；其 [Wiki 首頁](https://github.com/gontera/array30/wiki)重申免費授權原則。McArray 據這些公開聲明沿用一般碼、簡碼、特別碼與詞庫，保留原檔註記，不把它們重新授權為 MIT，也不把 Wiki 教學文章納入發行物。

### 聯想詞表

[OpenVanilla 的產生紀錄](https://github.com/openvanilla/openvanilla/commit/3575f31d53f1b48a06620422df38481054334374)指定上述 McBopomofo 來源及轉換指令。[該來源的 MIT 原文](https://github.com/openvanilla/McBopomofo/blob/969bc7fb3686e1519489b7fb558f2d6b0e839410/LICENSE.txt)已隨本專案保存。

以該版原始資料與 OpenVanilla 工具重建後，產物與本版 `associated-phrases.cin` 完全相同，SHA-256 為 `24e583855a1c5b743078ba6fa4704291502c6766e7c902080c2bb89bba38e09a`。聯想詞與注音查字使用不同年代的 McBopomofo 資料，兩者版本分開記錄。


## 本專案新增內容

根目錄 `LICENSE` 的 MIT 條款適用於本專案有權授權的新增程式、建置腳本與文件。第三方既有權利、BSD 的禁止冒用背書條件及各資料來源聲明繼續適用。

圖示由程式使用 macOS 系統字型繪製「行」字；不散布字型檔案。本公開專案不包含 ARCAI、Windows 安裝媒體或教學系統素材。
