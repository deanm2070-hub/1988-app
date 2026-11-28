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
