# 1998 正式版上線步驟

1. 到 https://supabase.com 用 GitHub 登入 → New project
   - Name：1998
   - Region：Northeast Asia (Tokyo)
   - Database password：自己設定並保存（不需要給任何人）
2. 左側 **SQL Editor** → New query → 把 `supabase/schema.sql` 整份貼上 → Run（看到 Success 即可，可重複執行）
3. 左側 **Authentication → Sign In / Providers → Email**：
   - 關閉 **Confirm email**（帳號是手機號碼，不會寄驗證信）
   - Minimum password length 設 6
4. **Project Settings → API**：複製 Project URL 與 anon public key，填進 `config.js`
   （service_role key 不要放進任何檔案或傳給別人）
5. 用自己的手機號碼在 App 註冊後，在 SQL Editor 執行下面這行，把自己設成管理員：
   ```sql
   update public.profiles set is_admin = true where phone = '你的手機號碼';
   ```

## 推播通知（v1.5.0 起）

1. 到 SQL Editor 重新執行最新的 `schema.sql`（會建立推播用的資料表與觸發器，重複執行沒關係）。
2. 左側選單 **Edge Functions** → **Deploy a new function** → **Via Editor**。
3. 函式名稱填 `push`，把 `supabase/functions/push/index.ts` 的內容整個貼上，按 **Deploy function**。
4. 部署好後進入 `push` 函式 → **Details**（或 Settings），把 **Enforce JWT Verification**（Verify JWT）關掉並儲存。
5. 用瀏覽器打開 `https://<你的專案>.supabase.co/functions/v1/push`，看到 `{"publicKey":"..."}` 就代表成功（第一次打開會自動產生推播金鑰）。

會員在 App 的「查通知」按「開啟」允許通知後，有人按聯絡就會收到推播。iPhone 需 iOS 16.4 以上，並且要從桌面圖示開啟 App。
