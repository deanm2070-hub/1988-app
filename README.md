# 1998 工班媒合

找工班・找工作・更簡單。業主依縣市、行政區、專業項目找工班；工班（含個人師傅）免費註冊接案。

## 目前狀態：可操作原型
- 單一頁面網頁 App（PWA），iPhone / Android 可「加入主畫面」當 App 使用
- 功能：找工班、找工作（工程需求）、查通知（誰聯絡我／誰看過我／訂閱條件）、會員方案、關於我
- 資料暫存在各自瀏覽器（localStorage），範例工班與案件皆為假資料
- 登入驗證碼、付款皆為模擬

## 檔案
- `index.html`：整個 App
- `manifest.webmanifest`、`sw.js`、`icons/`：手機安裝與離線用
- `logo.jpg`：品牌 Logo

## 下一步
1. 接上雲端資料庫與簡訊登入（建議 Supabase），讓所有人共用資料
2. 串接金流（綠界 / 藍新 定期定額）
3. 用 Capacitor 包成 App Store / Google Play 版本
