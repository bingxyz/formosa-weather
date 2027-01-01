# Formosa Weather

給台灣使用者的原生 macOS 選單列天氣 App。開發版本可手動選擇全台 368 個鄉鎮市區，並顯示附近測站的實測資料，包含氣溫、天氣現象、濕度、風速、測站名稱與觀測時間，另有未來 12 或 24 小時的氣溫折線圖與降雨預報。降雨機率依中央氣象署的 3 小時區間顯示。

## 本機建置

App 的最低部署目標為 macOS 13，建置需支援 Swift 6 的工具鏈。已在 macOS 26.5.1、Swift 6.3.1 和獨立安裝的 Xcode Command Line Tools 上建置。

```sh
./scripts/test.sh
./scripts/build-app.sh
open "build/Formosa Weather.app"
```

開啟後，從 macOS 選單列點選溫度或溫度計圖示。點擊面板左上角的地名即可切換縣市與鄉鎮市區。可在面板右上角齒輪選單的「API Key 設定」輸入金鑰並驗證。App 啟動時會靜默讀取既有的 `formosa-weather.cwa` 鑰匙圈項目。如果該項目需要額外授權，齒輪選單會顯示「從鑰匙圈讀取 API Key」，由使用者決定是否開啟系統授權視窗。 [中央氣象署開放資料平台與金鑰申請](https://opendata.cwa.gov.tw/)

## 資料與隱私

氣象資料來自中央氣象署的 10 分鐘綜觀與逐時觀測。App 以所選鄉鎮市區的預報代表點挑選附近的有效測站，面板標示實際測站與觀測時間。API Key 長期儲存在本機鑰匙圈。App 執行期間在記憶體重用已取得的金鑰，僅用 HTTPS 送至中央氣象署。每次更新天氣只使用記憶體中的金鑰。

本機建置的 App 使用臨時簽章，供開發測試。自動定位、開機啟動、發布簽章與公證仍待實作。 [資料架構](docs/architecture.md) · [MVP 功能與驗收](docs/mvp.md)
