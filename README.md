# Formosa Weather

給台灣使用者的原生 macOS 選單列天氣 App。開發版本可手動選擇全台 368 個鄉鎮市區，並顯示附近測站的實測資料，包含氣溫、天氣現象、濕度、風速、測站名稱與觀測時間，另有未來 12 或 24 小時的氣溫折線圖與降雨預報。短期降雨機率依中央氣象署的 3 小時區間顯示。圖表下方另有橫排七日預報，包含高低溫、天氣圖示及可用的降雨機率。

## 本機建置

App 的最低部署目標為 macOS 13，建置需支援 Swift 6 的工具鏈。已在 macOS 26.5.1、Swift 6.3.1 和獨立安裝的 Xcode Command Line Tools 上建置。

```sh
./scripts/test.sh
./scripts/build-app.sh
open "build/Formosa Weather.app"
```

開啟後，從 macOS 選單列點選天氣圖示。齒輪選單的「在選單列顯示氣溫」可開關圖示旁的實測溫度。點擊面板左上角的地名即可切換縣市與鄉鎮市區。可在面板右上角齒輪選單的「API Key 設定」輸入金鑰並驗證。App 會把金鑰儲存在自己建立的 `tw.formosa-weather.app.cwa` 鑰匙圈項目。若想沿用舊版或終端機儲存的 `formosa-weather.cwa`，可從齒輪選單選「從鑰匙圈匯入舊版 API Key」。macOS 可要求授權讀取舊項目；匯入會建立 App 自己的副本。 [中央氣象署開放資料平台與金鑰申請](https://opendata.cwa.gov.tw/)

點左上角地名後選「使用目前位置」，即可請 macOS 定位一次。App 在本機判斷所在的鄉鎮市區，並用該次定位找附近測站。若定位未授權、失敗或位於支援範圍外，仍可手動切換。界線圖資來自內政部國土測繪中心。 [鄉鎮市區界線資料集](https://data.gov.tw/dataset/7441) · [政府資料開放授權條款第 1 版](https://data.gov.tw/license)

## 資料與隱私

氣象資料來自中央氣象署的 10 分鐘綜觀與逐時觀測。App 以所選鄉鎮市區的預報代表點挑選附近的有效測站，面板標示實際測站與觀測時間。API Key 長期儲存在本機鑰匙圈。App 執行期間在記憶體重用已取得的金鑰，僅用 HTTPS 送至中央氣象署。每次更新天氣只使用記憶體中的金鑰。

定位座標只在本次 App 執行期間用於選站，CWA 請求只包含所需的鄉鎮名稱。重新開啟 App 時會保留上次的地區。若上次使用目前位置且定位權限仍有效，App 會在啟動時再定位一次；定位失敗時留在上次辨識的行政區。開機啟動、發布簽章與公證仍待實作。 [資料架構](docs/architecture.md) · [MVP 功能與驗收](docs/mvp.md)

## 本機簽章

`build-app.sh` 預設使用臨時簽章。若這台 Mac 已有可用的固定程式碼簽章身分，可用 `git config --local formosa.codesignIdentity '<身分雜湊>'` 指定，或用 `FORMOSA_CODESIGN_IDENTITY` 為單次建置覆寫。簽章私鑰留在本機鑰匙圈，Git 不追蹤這個設定。第一次切換簽章身分時，macOS 可能要求授權讀取已儲存的 API Key。

macOS 26.5.1 的本機測試中，同一張自簽憑證可讓不同版本通過簽章驗證並保持相同的指定需求，但登入鑰匙圈對缺少 Apple Team ID 的版本仍以執行檔雜湊比對存取權限。自簽更新後仍可能需要從齒輪選單重新授權讀取 API Key。

若日後透過 GitHub Releases 提供其他人安裝，發布版需另用 Developer ID 進行簽章和公證。 [Apple 的 macOS 發布簽章說明](https://developer.apple.com/documentation/xcode/creating-distribution-signed-code-for-the-mac/)
