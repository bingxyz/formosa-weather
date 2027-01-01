# Formosa Weather

給台灣使用者的原生 macOS 選單列天氣 App。使用 Swift、SwiftUI 與 AppKit 從零打造，直接串接中央氣象署（CWA）開放資料，由使用者自備 API Key（BYOK）。無後端伺服器、無額外帳號、無廣告，也無任何遙測。

## 畫面預覽

<p align="center">
  <img src="docs/images/weather-panel.png" alt="天氣面板" width="44%" valign="top" />
  <img src="docs/images/settings.png" alt="設定視窗" width="52%" valign="top" />
</p>

## 功能特色

- **選單列即時天氣**：
  - 左鍵點擊選單列圖示開啟天氣面板，右鍵（或 Control + 點擊）快速存取重新整理、設定、關於與結束。
  - 可在設定視窗即時預覽全部天氣圖示，並調整選單列顯示方式（圖示與氣溫／僅氣溫／僅圖示）、圖示配色（預設／彩色）與氣溫文字顏色（預設／自訂）。
  - 支援系統深色／淺色模式與登入時自動啟動（由 macOS 系統管理）。
- **實測與預報分離**：
  - **測站實測**：永遠顯示目前天氣，包含氣溫、天氣現象、相對濕度、風速、實際觀測站名稱、距參考點距離與觀測時間。
  - **七日預報與互動選日**：橫排顯示未來七日高低溫、天氣圖示與每日 12 小時時段最高降雨機率。點選任一日期即可在下方查看該日詳細預報，且不重新呼叫 API。
  - **詳細預報圖表**：預設顯示未來 24 小時（可切換 12／24 小時）氣溫折線圖與 3 小時區間降雨機率；選取前 3 日顯示當日 `00:00–24:00` 趨勢（過去無歷史資料時段留空），超出 3 日短期預報範圍則依中央氣象署原始 12 小時時段呈現。
- **全台 368 鄉鎮市區與本機離線定位**：
  - 內建全台 22 縣市、368 個鄉鎮市區清單，不須連網即可手動切換。
  - 支援「使用目前位置」進行一次 macOS 定位，在裝置端比對行政區界線並挑選附近測站；未授權、定位失敗或位於台灣以外時仍可手動選取地點。

## 系統需求與本機建置

- **執行環境**：macOS 13 以上
- **建置需求**：支援 Swift 6 的工具鏈（已在 macOS 26.5.1、Swift 6.3.1 與獨立安裝的 Xcode Command Line Tools 上建置驗證）

```sh
./scripts/test.sh
./scripts/build-app.sh
open "build/Formosa Weather.app"
```

## 申請與設定中央氣象署 API Key

1. 前往 [中央氣象署氣象資料開放平臺](https://opendata.cwa.gov.tw/) 註冊或登入帳號，於會員專區取得授權碼（API Key）。
2. 開啟 Formosa Weather 後，在選單列圖示上點右鍵選「設定…」（或開啟天氣面板後點右上角齒輪，亦可使用 `⌘,`）。
3. 於「氣象資料」區塊輸入 API Key 並按下「儲存並驗證」。

App 會將金鑰儲存在本機 macOS 鑰匙圈（`tw.formosa-weather.app.cwa`）。如果重新建置後 macOS 要求重新授權，可在設定視窗點「從鑰匙圈讀取 API Key」。舊版或終端機儲存的 `formosa-weather.cwa` 也可從設定視窗匯入。

## 資料來源與隱私

- **氣象資料**：[中央氣象署氣象資料開放平臺](https://opendata.cwa.gov.tw/)（10 分鐘綜觀 `O-A0003-001`、逐時觀測 `O-A0001-001`、鄉鎮未來 3 天與未來 1 週預報 `F-D0047-*`）。
- **地區清單**：取自中央氣象署「各縣市鄉鎮未來 3 天天氣預報」整理之 368 個鄉鎮市區代碼與代表點。[資料集](https://data.gov.tw/dataset/9309) · [政府資料開放授權條款第 1 版](https://data.gov.tw/license)
- **離線定位界線**：內政部國土測繪中心「鄉鎮市區界線（TWD97 經緯度）」。[資料集](https://data.gov.tw/dataset/7441) · [政府資料開放授權條款第 1 版](https://data.gov.tw/license)
- **隱私原則**：
  - API Key 僅存於本機 macOS Keychain，執行期間於記憶體重用，並僅透過 HTTPS 傳送至中央氣象署；錯誤與診斷輸出皆會遮蔽授權碼。
  - 定位座標僅留存於本次執行期間的記憶體中用於本機行政區比對與選站，傳給中央氣象署的請求只包含鄉鎮名稱；不傳送使用者位置或行為資料至任何第三方伺服器。
  - 重新開啟 App 時會還原上次的地區；若上次使用目前位置且權限仍有效，啟動時會再定位一次，失敗則留在上次辨識的行政區。

## 本機簽章與已知限制

- `build-app.sh` 預設使用臨時（ad-hoc）簽章。若這台 Mac 已有固定程式碼簽章身分，可用 `git config --local formosa.codesignIdentity '<身分雜湊>'` 指定，或用 `FORMOSA_CODESIGN_IDENTITY` 為單次建置覆寫（Git 不追蹤此設定）。
- macOS 26.5.1 的本機測試中，自簽憑證更新版本後，登入鑰匙圈對缺少 Apple Team ID 的執行檔仍以雜湊比對存取權限，重新建置後可能需在設定視窗重新授權讀取 API Key。
- **發布與 Gatekeeper 限制**：本專案目前尚未進行 Apple Developer ID 簽章與公證（Notarization），請勿將自行建置版本視為已公證的發布版，也不建議為執行未公證程式而全面停用 macOS Gatekeeper 安全保護。若日後提供預編譯的 GitHub Releases，需另行完成 Developer ID 簽章與公證流程（[Apple 官方說明](https://developer.apple.com/documentation/xcode/creating-distribution-signed-code-for-the-mac/)）。

## 相關文件與授權

- [MVP 功能與驗收](docs/mvp.md)
- [氣象資料架構](docs/architecture.md)
- 本專案原始碼採用 [MIT License](LICENSE) 授權。隨附之政府開放資料（地區清單與鄉鎮市區界線）分別依 [政府資料開放授權條款第 1 版](https://data.gov.tw/license) 使用並保留署名。
