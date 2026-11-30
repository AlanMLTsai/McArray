# 麥香行列 McArray

麥香行列是一套免費的 macOS 行列30輸入法，目前支援 Apple Silicon（M 系列晶片）Mac。以香草輸入法 OpenVanilla 為基礎，採用 Rust 輸入核心，並參考小麥注音 McBopomofo 的實用功能，使用其注音查字資料。

## 開發緣起

我使用行列輸入法已經三十多年。從求學到工作，行列一直是我每天使用的工具，也讓我長年受益。在這裡，首先要感謝行列輸入法的創作者廖明德先生。

我沒有專業程式開發背景，但一直很喜歡研究電腦工具。2026 年開始使用 Claude Code、Codex 等 AI 開發工具後，我終於有機會把一些想法做出來。這次花了大約兩週，以香草輸入法為基礎，重新實作 Rust 輸入核心，再參考小麥注音的功能，逐步做成適合自己與家人使用的行列輸入法。

2026 年 10 月 31 日，這套輸入法初步完成。得知廖明德先生辭世的消息後，我很感念他多年來的付出，也希望延續他樂於分享的精神，把這個小小的成果免費提供給行列同好。

## 名字的由來

最初，我直接把程式稱為「行列30」。分享到臉書行列社群後，長期維護行列鍵碼表的 Gontera Yeh（gontera，大家熟悉的刀兄）提醒我：「行列30」是通用的輸入法名稱，另取產品名稱比較容易辨識。

知道這個專案以香草輸入法為基礎，又參考小麥注音後，刀兄建議取名為「麥香行列」。我很喜歡這個名字，也因此採用了 **麥香行列 McArray**。

刀兄也建議透過 GitHub 分享原始碼與安裝包，方便大家下載、研究與使用。這就是這個專案來到 GitHub 的緣由。

## 感謝

- **廖明德先生**：創造行列輸入法，讓我們多年來受益。
- **Gontera Yeh（gontera／刀兄）**：長期整理、維護行列鍵碼表，並提供命名與 GitHub 分享的建議。本版採用其 **v2026-1.11（2026-10-14）** 一般鍵碼表。
- **OpenVanilla 作者與貢獻者**：提供香草輸入法的架構與程式基礎。
- **McBopomofo 作者與貢獻者**：提供小麥注音的開源成果、查字資料與功能設計參考。

麥香行列由本專案獨立維護。各項程式與資料的來源、採用版本及授權，請參閱 [致謝與第三方資料](docs/THIRD_PARTY.md)。

希望這個工具，也能幫上其他行列使用者的忙。

## 下載與安裝

**麥香行列 0.6.8（build 25）** 適用於 Apple Silicon Mac。安裝請下載 `McArray-0.6.8-mac-arm64.pkg`。版本頁也提供原始碼、檔案檢查碼與授權說明。[下載 Mac 安裝包](https://github.com/AlanMLTsai/McArray/releases/download/v0.6.8/McArray-0.6.8-mac-arm64.pkg) ／ [0.6.8 版本頁](https://github.com/AlanMLTsai/McArray/releases/tag/v0.6.8)

- 適用於 Apple Silicon（M 系列晶片）Mac；本版沒有 Intel Mac 或 Windows 安裝包。
- App 使用本機完整性簽章；安裝包未使用 Apple Developer ID 簽署，亦未經 Apple 公證。
- 已在 Apple M4 Max／macOS 27.2.1 安裝並完成試打。建置設定的最低系統版本為 macOS 12，較舊系統仍待實機確認。
- 首次安裝、瀏覽器下載後的系統放行及其他 Mac 的實際操作，仍待使用者回報。

請先閱讀 [安裝與更新](docs/INSTALL.md)，再依 [操作說明](docs/USAGE.md)使用。已安裝「行列30 Rust」或「行列30」Rust 版的使用者可直接更新，原有設定、個人詞庫與常用符號沿用。

## 主要功能

以下畫面取自麥香行列 Mac 0.6.8（build 25）。個人詞庫使用示範詞句。

### 行列30 選字與聯想詞

下圖按了 **6−**（H 鍵），第二格是「病」，按 **2** 就能選取。「簡 6− [2]」是這個字的簡碼提示。輸入整個詞也有詞碼，例如打 **2↓ 0− 3↓ 5−** 再按單引號，就能輸入內建詞「台灣」。

<img src="https://github.com/AlanMLTsai/McArray/releases/download/v0.6.8/McArray-0.6.8-candidates.png" alt="行列候選列顯示方、病、施等十個字，病在第二格，下方標示簡 6− [2]" width="782">

開啟聯想詞後，打出「大」會出現「家」、「學」等候選。這時按 **Shift＋1** 就能接成「大家」。有特別碼的候選字，下方也會顯示「特」和對應的鍵位。

<img src="https://github.com/AlanMLTsai/McArray/releases/download/v0.6.8/McArray-0.6.8-association.png" alt="輸入大之後的聯想詞候選列，Shift＋1 選家，Shift＋2 選學；家下方列有簡碼及特別碼" width="840">

### 行列查碼

按 **Option＋／** 開啟「行列查碼」。在「貼字查碼」貼上「她喜歡行列」，點左側的「她」，右側就會列出讀音、一般碼、簡碼和特別碼。

<img src="https://github.com/AlanMLTsai/McArray/releases/download/v0.6.8/McArray-0.6.8-lookup.png" alt="貼字查碼選到她，右側列出一般碼 2↑ 5− 3− 2−、簡碼位置和特別碼 2↑ 2−" width="650">

<details>
<summary>只知道讀音時，怎麼查「她」？</summary>

切到「注音查字」，用標準注音鍵輸入 **ㄊㄚ**，按空白鍵指定一聲，再從同音字裡點「她」，就能查到相同的行列碼。

<img src="https://github.com/AlanMLTsai/McArray/releases/download/v0.6.8/McArray-0.6.8-phonetic.png" alt="注音查字輸入ㄊㄚ，左側可選他、她、它等同音字，右側顯示她的行列碼" width="650">

</details>

### 個人詞庫

從輸入來源選單開啟「個人詞庫…」，新增常打的詞句。以「麥香行列」為例，可以採用建議詞碼，也可以自己指定。儲存後，點左側清單中的詞就能修改或刪除。

<img src="https://github.com/AlanMLTsai/McArray/releases/download/v0.6.8/McArray-0.6.8-dictionary.png" alt="個人詞庫左側有台灣、行列輸入法、麥香行列三筆示範詞，右側可編輯麥香行列的詞句和詞碼" width="720">

<details>
<summary>看一次匯入多個詞的預覽</summary>

點「批次匯入…」後，可以貼上每行一個詞的清單，也可以讀取純文字檔。按「預覽詞碼」會看到下圖。「台灣」已經在詞庫裡，會略過。替「鍵盤練習」選好詞碼後，按「匯入」就會加入「鍵盤練習」和「中文輸入」兩筆。

<img src="https://github.com/AlanMLTsai/McArray/releases/download/v0.6.8/McArray-0.6.8-import.png" alt="批次匯入預覽列出三筆詞，台灣標為重複略過，鍵盤練習和中文輸入標為可匯入" width="760">

</details>

### 符號、日期與時間

按 **Esc 下方的反引號鍵** 開啟符號面板，在左側選「常用符號」，點一下就能輸入 **✓、✔、✗、✘ 或 ✉**。在測試用 Mac 上，這個分類的 26 個符號剛好一頁就能看完。

<img src="https://github.com/AlanMLTsai/McArray/releases/download/v0.6.8/McArray-0.6.8-common-symbols.png" alt="符號面板選到常用符號，26 個符號在同一頁，可看到細、粗兩種勾號與叉號，以及信封" width="700">

這台 Mac 的 15 個分類合計 1,290 個符號。0.6.8 保留前版新增的 320 個符號，移除 20 個需要額外字型的符號和 1 個 Unicode 保留編號。

<details>
<summary>看首頁十格常用符號，以及日期／時間選單</summary>

最常用的十個符號可以放在「常用首頁」，按 **1 到 9 或 0** 直接輸入對應的符號。例如下圖的 **2** 是「★」。點「管理常用」可以更換符號或調整位置。

<img src="https://github.com/AlanMLTsai/McArray/releases/download/v0.6.8/McArray-0.6.8-favorites.png" alt="常用首頁顯示十個有數字的格子，2 是星號，3 到 6 是方向箭頭，0 是攝氏度" width="700">

在符號面板按 **D**，再按 **1 到 8** 選格式即可插入當下的日期或時間。下圖以同一個下午 2 點 05 分示範西元、民國和 24 小時制等寫法。

<img src="https://github.com/AlanMLTsai/McArray/releases/download/v0.6.8/McArray-0.6.8-date-time.png" alt="日期與時間選單列出八種格式，包括西元及民國日期、14:05、下午 2:05 和日期加時間" width="374">

</details>

### 中文標點與左右 Shift

打中文時也能直接輸入 **Mac？**。按住右 Shift 打 **M**，換左 Shift 打 **A、C**，最後按 **Shift＋／** 就會得到全形問號「？」。

<details>
<summary>看「直接輸入中文標點」與「右 Shift 輸入大寫英文」的設定位置</summary>

在「麥香行列偏好設定…」選左側的「行列」，就能個別開關這兩項功能。開啟直接中文標點時，**Shift＋3、4、5** 也能直接打出「＃、＄、％」。

<img src="https://github.com/AlanMLTsai/McArray/releases/download/v0.6.8/McArray-0.6.8-shift-punctuation.png" alt="行列偏好設定已勾選直接輸入中文標點與右 Shift 輸入大寫英文，並列出各個標點快捷鍵" width="640">

</details>

## 資料與隱私

字碼查詢與個人詞庫在本機處理。本版沒有帳號、雲端同步、遙測或自動更新功能。安裝包不包含任何使用者的個人詞庫、學習紀錄或偏好設定。

個人詞庫與常用符號由程式存放於 `~/Library/Application Support/Array30Rust/`。改名保留既有路徑，讓舊版資料可以繼續使用。

## 已知限制

- 在 cmux 0.65.2 終端焦點下，部分輸入法選單操作可能不會開啟視窗；「行列查碼」可使用 Option＋／，偏好設定可先切到「文字編輯」再開啟。
- 符號面板與對應的鍵碼候選依所在 Mac 的系統字型篩選，各台 Mac 可見的數量可能不同。舊收藏中已移除的符號會留空，其餘格子保留原編號。
- 曾收到聯想詞影響 H 字根的回報，目前尚未重現；如遇到，請提供不含私人內容的輸入步驟。
- 本版未提供中英混打、AI 功能或自動更新。新版發布後須自行下載安裝。

## 原始碼與參與

自行編譯請見 [建置說明](docs/BUILDING.md)，問題回報與修改建議請見 [參與方式](docs/CONTRIBUTING.md)。版本差異見 [更新紀錄](docs/CHANGELOG.md)。

本機測試與待驗項目分別列於 [驗證範圍](docs/TESTING.md)，本版下載內容見 [發布說明](docs/RELEASE_NOTES.md)。

本專案新增程式採用 [MIT License](LICENSE)。沿用程式、碼表及詞庫各自適用原授權或來源聲明；MIT 不取代第三方條款。原作者的版權文字保留在原始檔、`licenses/` 與 App 內的授權資料。
