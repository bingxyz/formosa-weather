<p align="center">
  <img src="docs/images/app-icon.png" alt="Formosa Weather App Icon" width="112" />
</p>

<h1 align="center">Formosa Weather</h1>

<p align="center">
  專為台灣設計的原生 macOS 選單列天氣 App 🇹🇼<br/>
  直接串接中央氣象署（CWA）開放資料 · 自備 API Key · 無後端、無廣告
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-13%2B-007AFF?style=flat-square&logo=apple&logoColor=white" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/Swift-6-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6" />
  <a href="https://github.com/bingxyz/formosa-weather/releases"><img src="https://img.shields.io/github/v/release/bingxyz/formosa-weather?style=flat-square&label=Release" alt="Latest Release" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-34C759?style=flat-square" alt="MIT License" /></a>
</p>

<p align="center">
  <img src="docs/images/weather-panel.png" alt="深色模式天氣面板" width="46%" valign="top" />
  <img src="docs/images/weather-panel-light.png" alt="淺色模式天氣面板" width="46%" valign="top" />
</p>

<p align="center">
  <img src="docs/images/settings.png" alt="設定視窗" width="44%" valign="top" />
  <img src="docs/images/request-statistics.png" alt="請求統計視窗" width="48%" valign="top" />
</p>

## ✨ 特色

- 🌤️ **選單列原生體驗**：左鍵開天氣面板、右鍵快速操作（含常用地點切換與本機 API 請求統計）；支援小數點氣溫、圖示配色（預設／彩色）、自訂文字顏色、氣象特報圓點與登入時啟動。
- ⚠️ **氣象警特報警示**：整合一般警特報與低溫／高溫燈號（紅／橙／黃），有特報時自動於面板頂部顯示可展開警示與燈號分級標準，平時不佔版面。
- 📊 **測站實測與互動預報**：上方顯示附近測站實測、體感溫度、當日極值、濕度、風向、累積雨量與紫外線（含鄰近測站備援與即時懸停細節），滑鼠移至測站名稱即可展開二級詳情面板檢視氣壓、露點、風向圓環、蒲福風級、日出日落進度與測站資訊；下方支援 6 / 12 / 24 小時趨勢圖，滑鼠懸停（含觸控板震動回饋）即可檢視逐時氣溫、體感與降雨機率。
- 📡 **即時氣象影像**：點擊面板右上角影像圖示即可展開二級浮動面板，整合**雷達回波**（臺灣鄰近／較大範圍，附目前位置藍點標記）、**日累積雨量**（小間距／大間距）與**衛星雲圖**（臺灣／東亞），皆採按需載入與本機記憶體快取。
- 📅 **七日預報互動選日**：點選任一天直接在下方切換該日預報，不重新呼叫 API；前 3 日顯示當日趨勢圖，第 4–7 日依原始 12 小時時段顯示。
- 🗺️ **全台 368 鄉鎮市區、常用地點與離線定位**：內建全台地區清單與行政區界線，支援最多 6 個常用地點一鍵切換（面板與右鍵選單同步）；定位完全在裝置端比對、不外傳座標，並於啟動與 Mac 喚醒時自動偵測位置變更並更新天氣。

## 📦 安裝與使用

需求：**macOS 13 以上**（預編譯版為 Apple Silicon）。

### 方式一：從 GitHub Releases 下載

1. 至 [Releases](https://github.com/bingxyz/formosa-weather/releases) 下載最新 `.zip` 並解壓縮。
2. 將 `Formosa Weather.app` 拖入「應用程式（`/Applications`）」。
3. 因本專案尚未經過 Apple Developer ID 簽章與公證，首次開啟被 macOS 阻擋時，請至「**系統設定 → 隱私權與安全性**」最下方針對本 App 點選「**強制打開**」（舊版系統顯示「仍要打開」），不需停用 Gatekeeper：

   <img src="docs/images/gatekeeper-allow.png" alt="於系統設定的隱私權與安全性中點選強制打開" width="560" />

### 方式二：自行本機建置（需 Swift 6 工具鏈）

```sh
./scripts/test.sh
./scripts/build-app.sh
open "build/Formosa Weather.app"
```

### 🔑 設定中央氣象署 API Key

1. 至 [中央氣象署氣象資料開放平臺](https://opendata.cwa.gov.tw/) 免費申請授權碼（API Key）。
2. 在選單列圖示點右鍵選「設定…」（或按 `⌘,`），於「氣象資料」輸入並儲存。

> [!NOTE]
> **更新提醒**：由於未具備 Apple Team ID 簽章，更新版本後首次啟動可能需要重新授權讀取鑰匙圈中的 API Key 一次。

## 🔒 隱私與資料來源

- **隱私**：API Key 僅存於本機 macOS 鑰匙圈，僅以 HTTPS 傳給中央氣象署；定位座標只用於本次執行的本機選站；API 請求統計僅保留於本機，不記錄金鑰與定位資訊；啟動或手動檢查更新時僅連線至 GitHub Releases API 比對版本號，不傳送個人資料。
- **氣象資料**：[中央氣象署開放資料平臺](https://opendata.cwa.gov.tw/)（`O-A0003-001`、`O-A0001-001`、`O-A0058-001/003`、`O-A0040-001/002`、`O-B0028-002/003`、`F-D0047-*`、`W-C0033-002/004/005`）。
- **行政區與界線圖資**：[中央氣象署 368 鄉鎮資料集](https://data.gov.tw/dataset/9309)、[內政部國土測繪中心鄉鎮市區界線](https://data.gov.tw/dataset/7441)（皆依[政府資料開放授權條款第 1 版](https://data.gov.tw/license)使用）。

<details>
<summary>🛠️ 開發者資訊（本機簽章與技術文件）</summary>

- `build-app.sh` 預設使用臨時（ad-hoc）簽章；可用 `git config --local formosa.codesignIdentity '<身分雜湊>'` 或 `FORMOSA_CODESIGN_IDENTITY` 指定本機簽章身分。
- 詳細需求與資料架構見 [MVP 功能與驗收](docs/mvp.md) 與 [氣象資料架構](docs/architecture.md)。

</details>

## 📄 授權

程式碼採用 [MIT License](LICENSE) 授權；隨附之政府開放資料依其原始開放授權條款使用。
