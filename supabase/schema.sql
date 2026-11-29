-- 1998 工班媒合平台：Supabase 資料庫設定
-- 用法：Supabase 後台 → SQL Editor → New query → 整份貼上 → Run。可以重複執行。

create extension if not exists pgcrypto;

-- ========== 會員資料 ==========
create table if not exists public.profiles(
  id uuid primary key references auth.users(id) on delete cascade,
  phone text unique not null check (phone ~ '^09[0-9]{8}$'),
  role text check (role in ('owner','crew','biz')),
  name text not null default '',
  contact text not null default '',
  line text not null default '',
  city text not null default '',
  tax text not null default '',
  photo_url text not null default '',
  onboarded boolean not null default false,
  is_admin boolean not null default false,
  created_at timestamptz not null default now()
);

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select is_admin from public.profiles where id = auth.uid()), false)
$$;

-- 註冊時自動建立會員資料（手機號碼放在 user metadata 的 phone）
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles(id, phone) values (new.id, new.raw_user_meta_data->>'phone')
  on conflict (id) do nothing;
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- 一般會員不能改自己的手機、管理員身分
create or replace function public.guard_profile() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  -- auth.uid() 為空代表是在 Supabase 後台 SQL Editor 直接操作，不限制
  if auth.uid() is not null and not public.is_admin() then
    new.phone := old.phone; new.is_admin := old.is_admin;
  end if;
  return new;
end $$;
drop trigger if exists guard_profile on public.profiles;
create trigger guard_profile before update on public.profiles
  for each row execute function public.guard_profile();

alter table public.profiles enable row level security;
drop policy if exists "profiles read" on public.profiles;
create policy "profiles read" on public.profiles for select to authenticated using (id = auth.uid() or public.is_admin());
drop policy if exists "profiles update" on public.profiles;
create policy "profiles update" on public.profiles for update to authenticated using (id = auth.uid() or public.is_admin());

-- ========== 工班 ==========
create table if not exists public.crews(
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  kind text not null check (kind in ('個人師傅','工班團隊','公司行號')),
  name text not null check (length(name) between 1 and 60),
  tax text not null default '',
  boss text not null default '',
  phone text not null check (phone ~ '^09[0-9]{8}$'),
  line text not null check (length(line) between 1 and 60),
  years int not null default 0 check (years between 0 and 80),
  trades text[] not null check (cardinality(trades) between 1 and 20),
  cities text[] not null check (cardinality(cities) between 1 and 22),
  skills text[] not null default '{}',
  avail text not null default '可接案',
  intro text not null default '' check (length(intro) <= 1000),
  photo_url text not null default '',
  logo_url text not null default '',
  verified boolean not null default false,   -- 認證工班：管理員審核後開啟
  top boolean not null default false,        -- 置頂：管理員開啟
  deleted_at timestamptz,                     -- 停用（只有管理員能停用，評價會保留）
  created_at timestamptz not null default now()
);
-- 一個手機、LINE ID、統編只能註冊一個工班（停用的也算）
create unique index if not exists crews_phone_key on public.crews(phone);
create unique index if not exists crews_line_key on public.crews(lower(regexp_replace(trim(line), '^@', '')));
create unique index if not exists crews_tax_key on public.crews(tax) where tax <> '';

create or replace function public.guard_crew() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not public.is_admin() then
    if tg_op = 'INSERT' then
      new.verified := false; new.top := false; new.deleted_at := null; new.owner_id := auth.uid();
    else
      new.verified := old.verified; new.top := old.top; new.deleted_at := old.deleted_at; new.owner_id := old.owner_id;
    end if;
  end if;
  return new;
end $$;
drop trigger if exists guard_crew on public.crews;
create trigger guard_crew before insert or update on public.crews
  for each row execute function public.guard_crew();

alter table public.crews enable row level security;
drop policy if exists "crews read" on public.crews;
create policy "crews read" on public.crews for select to authenticated using (deleted_at is null or owner_id = auth.uid() or public.is_admin());
drop policy if exists "crews insert" on public.crews;
create policy "crews insert" on public.crews for insert to authenticated with check (owner_id = auth.uid());
drop policy if exists "crews update" on public.crews;
create policy "crews update" on public.crews for update to authenticated using (owner_id = auth.uid() or public.is_admin());

-- ========== 施工實績 ==========
create table if not exists public.works(
  id uuid primary key default gen_random_uuid(),
  crew_id uuid not null references public.crews(id) on delete cascade,
  title text not null default '施工實績' check (length(title) <= 80),
  year text not null default '—' check (length(year) <= 20),
  photo_url text not null default '',
  created_at timestamptz not null default now()
);
create index if not exists works_crew on public.works(crew_id);
alter table public.works enable row level security;
drop policy if exists "works read" on public.works;
create policy "works read" on public.works for select to authenticated using (true);
drop policy if exists "works write" on public.works;
create policy "works write" on public.works for all to authenticated
  using (exists(select 1 from public.crews c where c.id = crew_id and (c.owner_id = auth.uid() or public.is_admin())))
  with check (exists(select 1 from public.crews c where c.id = crew_id and (c.owner_id = auth.uid() or public.is_admin())));

-- ========== 工程需求 ==========
create table if not exists public.jobs(
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  title text not null check (length(title) between 1 and 80),
  city text not null,
  dist text not null default '',
  start_text text not null default '可討論',
  budget text not null default '依報價',
  phone text not null check (phone ~ '^0[0-9]{8,9}$'),
  owner_name text not null default '',
  trades text[] not null check (cardinality(trades) between 1 and 20),
  descr text not null default '' check (length(descr) <= 1000),
  created_at timestamptz not null default now()
);
alter table public.jobs enable row level security;
drop policy if exists "jobs read" on public.jobs;
create policy "jobs read" on public.jobs for select to authenticated using (true);
drop policy if exists "jobs insert" on public.jobs;
create policy "jobs insert" on public.jobs for insert to authenticated with check (owner_id = auth.uid());
drop policy if exists "jobs delete" on public.jobs;
create policy "jobs delete" on public.jobs for delete to authenticated using (owner_id = auth.uid() or public.is_admin());

-- ========== 評價（每人對每個工班一則，可修改） ==========
create table if not exists public.reviews(
  id uuid primary key default gen_random_uuid(),
  crew_id uuid not null references public.crews(id) on delete cascade,
  user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  reviewer_name text not null default '',
  stars int not null check (stars between 1 and 5),
  body text not null default '' check (length(body) <= 300),
  updated_at timestamptz not null default now(),
  unique(crew_id, user_id)
);
create or replace function public.guard_review() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.user_id := auth.uid();
  new.reviewer_name := coalesce(nullif((select name from public.profiles where id = auth.uid()), ''), '會員');
  new.updated_at := now();
  if exists(select 1 from public.crews where id = new.crew_id and owner_id = auth.uid()) then
    raise exception '不能評價自己的工班';
  end if;
  return new;
end $$;
drop trigger if exists guard_review on public.reviews;
create trigger guard_review before insert or update on public.reviews
  for each row execute function public.guard_review();
alter table public.reviews enable row level security;
drop policy if exists "reviews read" on public.reviews;
create policy "reviews read" on public.reviews for select to authenticated using (true);
drop policy if exists "reviews insert" on public.reviews;
create policy "reviews insert" on public.reviews for insert to authenticated with check (user_id = auth.uid());
drop policy if exists "reviews update" on public.reviews;
create policy "reviews update" on public.reviews for update to authenticated using (user_id = auth.uid());
drop policy if exists "reviews delete" on public.reviews;
create policy "reviews delete" on public.reviews for delete to authenticated using (public.is_admin());

-- ========== 關注 ==========
create table if not exists public.follows(
  user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  kind text not null check (kind in ('crew','job')),
  target_id uuid not null,
  created_at timestamptz not null default now(),
  primary key(user_id, kind, target_id)
);
alter table public.follows enable row level security;
drop policy if exists "follows own" on public.follows;
create policy "follows own" on public.follows for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

-- ========== 儲存的篩選條件 ==========
create table if not exists public.saved_filters(
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  type text not null check (type in ('crew','job')),
  city text not null default '',
  dist text not null default '',
  trade text not null default '',
  created_at timestamptz not null default now()
);
alter table public.saved_filters enable row level security;
drop policy if exists "filters own" on public.saved_filters;
create policy "filters own" on public.saved_filters for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

-- ========== 誰看過我／誰聯絡我 ==========
create table if not exists public.events(
  id bigint generated always as identity primary key,
  actor_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  kind text not null check (kind in ('view','contact')),
  crew_id uuid references public.crews(id) on delete cascade,
  job_id uuid references public.jobs(id) on delete cascade,
  created_at timestamptz not null default now(),
  check ((crew_id is null) <> (job_id is null))
);
create index if not exists events_crew on public.events(crew_id, created_at desc);
create index if not exists events_job on public.events(job_id, created_at desc);
create index if not exists events_actor on public.events(actor_id, created_at desc);
alter table public.events enable row level security;
drop policy if exists "events insert" on public.events;
create policy "events insert" on public.events for insert to authenticated with check (actor_id = auth.uid());
drop policy if exists "events read own" on public.events;
create policy "events read own" on public.events for select to authenticated using (actor_id = auth.uid());

-- 我的工班／需求被誰看過、被誰聯絡（最近 60 天，同一人同一天只算一次）
drop function if exists public.my_events();
create or replace function public.my_events()
returns table(kind text, actor_name text, actor_role text, actor_city text, target text, target_kind text, at timestamptz)
language sql stable security definer set search_path = public as $$
  select * from (
    select distinct on (e.kind, e.actor_id, coalesce(e.crew_id, e.job_id), (e.created_at at time zone 'Asia/Taipei')::date)
      e.kind, coalesce(nullif(p.name,''),'會員'), coalesce(p.role,''), p.city,
      coalesce(c.name, j.title), case when e.crew_id is not null then 'crew' else 'job' end, e.created_at
    from public.events e
    join public.profiles p on p.id = e.actor_id
    left join public.crews c on c.id = e.crew_id
    left join public.jobs j on j.id = e.job_id
    where e.actor_id <> auth.uid()
      and e.created_at > now() - interval '60 days'
      and (c.owner_id = auth.uid() or j.owner_id = auth.uid())
    order by e.kind, e.actor_id, coalesce(e.crew_id, e.job_id), (e.created_at at time zone 'Asia/Taipei')::date, e.created_at desc
  ) x order by 7 desc limit 300
$$;

-- ========== 管理員：會員列表、重設密碼 ==========
create or replace function public.admin_reset_password(p_phone text, p_password text) returns void
language plpgsql security definer set search_path = public, auth, extensions as $$
begin
  if not public.is_admin() then raise exception '需要管理員權限'; end if;
  if length(p_password) < 6 then raise exception '密碼至少 6 碼'; end if;
  update auth.users set encrypted_password = crypt(p_password, gen_salt('bf'))
   where id = (select id from public.profiles where phone = p_phone);
  if not found then raise exception '找不到這個手機號碼'; end if;
end $$;
revoke all on function public.admin_reset_password(text, text) from public, anon;
grant execute on function public.admin_reset_password(text, text) to authenticated;
revoke all on function public.my_events() from public, anon;
grant execute on function public.my_events() to authenticated;

-- ========== 照片儲存空間（公開讀取，只能上傳到自己的資料夾） ==========
insert into storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
values ('media', 'media', true, 3145728, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = true, file_size_limit = 3145728, allowed_mime_types = array['image/jpeg','image/png','image/webp'];
drop policy if exists "media upload own" on storage.objects;
create policy "media upload own" on storage.objects for insert to authenticated
  with check (bucket_id = 'media' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "media delete own" on storage.objects;
create policy "media delete own" on storage.objects for delete to authenticated
  using (bucket_id = 'media' and (storage.foldername(name))[1] = auth.uid()::text);

-- ========== 用手機號碼註冊 ==========
-- Supabase 的 Email 註冊會拒絕「手機號碼@虛擬網域」這種帳號，所以改由資料庫直接建立帳號，
-- 之後一樣用 signInWithPassword 登入（帳號 = 手機號碼@phone.1998.app）。
create or replace function public.register_phone(p_phone text, p_password text) returns void
language plpgsql security definer set search_path = public, auth, extensions as $$
declare v_id uuid := gen_random_uuid(); v_email text := p_phone || '@phone.1998.app';
begin
  if p_phone !~ '^09[0-9]{8}$' then raise exception '手機號碼格式不正確'; end if;
  if length(coalesce(p_password,'')) < 6 then raise exception '密碼至少 6 碼'; end if;
  if exists(select 1 from auth.users where email = v_email) or exists(select 1 from public.profiles where phone = p_phone) then
    raise exception '這個手機號碼已經註冊過，請改用登入';
  end if;
  insert into auth.users(instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
    confirmation_token, email_change, email_change_token_new, recovery_token)
  values ('00000000-0000-0000-0000-000000000000', v_id, 'authenticated', 'authenticated', v_email,
    crypt(p_password, gen_salt('bf')), now(),
    '{"provider":"email","providers":["email"]}'::jsonb, jsonb_build_object('phone', p_phone), now(), now(),
    '', '', '', '');
  insert into auth.identities(id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
  values (gen_random_uuid(), v_id, v_id::text,
    jsonb_build_object('sub', v_id::text, 'email', v_email, 'email_verified', true, 'phone_verified', false),
    'email', now(), now(), now());
end $$;
revoke all on function public.register_phone(text, text) from public;
grant execute on function public.register_phone(text, text) to anon, authenticated;

-- ========== 專業項目選單（管理員可新增、刪除；會員自訂的新項目也會加進來給大家選） ==========
create table if not exists public.trade_options(
  name text primary key check (length(trim(name)) between 1 and 20),
  sort int not null default 100,
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
insert into public.trade_options(name, sort)
select x, i from unnest(array['泥作','水電','木作','油漆','磁磚','防水','鋼筋','模板','鐵工','拆除','輕隔間','系統櫃','冷氣空調','鋁門窗','土方','清潔']) with ordinality as t(x, i)
on conflict (name) do nothing;
alter table public.trade_options enable row level security;
drop policy if exists "trades read" on public.trade_options;
create policy "trades read" on public.trade_options for select to authenticated using (true);
drop policy if exists "trades add" on public.trade_options;
create policy "trades add" on public.trade_options for insert to authenticated with check (true);
drop policy if exists "trades delete" on public.trade_options;
create policy "trades delete" on public.trade_options for delete to authenticated using (public.is_admin());

-- ========== 後台統計：在線人數、註冊人數、縣市分布 ==========
alter table public.profiles add column if not exists last_seen timestamptz;
create index if not exists profiles_last_seen on public.profiles(last_seen);
-- App 開著時每分鐘回報一次「我在線上」
create or replace function public.touch() returns void
language sql security definer set search_path = public as $$
  update public.profiles set last_seen = now() where id = auth.uid()
$$;
create or replace function public.admin_stats() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb; tz text := 'Asia/Taipei';
begin
  if not public.is_admin() then raise exception '需要管理員權限'; end if;
  select jsonb_build_object(
    'online',   (select count(*) from profiles where last_seen > now() - interval '5 minutes'),
    'active_today', (select count(*) from profiles where (last_seen at time zone tz)::date = (now() at time zone tz)::date),
    'active_7d',(select count(*) from profiles where last_seen > now() - interval '7 days'),
    'total',    (select count(*) from profiles),
    'today',    (select count(*) from profiles where (created_at at time zone tz)::date = (now() at time zone tz)::date),
    'd7',       (select count(*) from profiles where created_at > now() - interval '7 days'),
    'd30',      (select count(*) from profiles where created_at > now() - interval '30 days'),
    'crews',    (select count(*) from crews where deleted_at is null),
    'jobs',     (select count(*) from jobs),
    'reviews',  (select count(*) from reviews),
    'roles',    (select coalesce(jsonb_object_agg(k, n), '{}'::jsonb) from (select coalesce(role,'none') k, count(*) n from profiles group by 1) x),
    'cities',   (select coalesce(jsonb_agg(jsonb_build_object('city', k, 'n', n, 'crew', c) order by n desc), '[]'::jsonb) from
                  (select coalesce(nullif(city,''),'未填') k, count(*) n, count(*) filter (where role='crew') c from profiles group by 1) x),
    'crew_cities', (select coalesce(jsonb_agg(jsonb_build_object('city', k, 'n', n) order by n desc), '[]'::jsonb) from
                  (select unnest(cities) k, count(*) n from crews where deleted_at is null group by 1) x),
    'daily',    (select jsonb_agg(jsonb_build_object('d', to_char(d,'MM/DD'), 'n',
                   (select count(*) from profiles where (created_at at time zone tz)::date = d)) order by d)
                 from generate_series((now() at time zone tz)::date - 13, (now() at time zone tz)::date, interval '1 day') g(d0), lateral (select g.d0::date d) z)
  ) into r;
  return r;
end $$;

-- ========== 推播通知（有人聯絡你時，手機跳通知、桌面圖示顯示數字） ==========
create extension if not exists pg_net;
alter table public.profiles add column if not exists notify_seen_at timestamptz;

-- 每支手機的推播訂閱
create table if not exists public.push_subs(
  endpoint text primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  p256dh text not null,
  auth text not null,
  created_at timestamptz not null default now()
);
create index if not exists push_subs_user on public.push_subs(user_id);
alter table public.push_subs enable row level security;  -- 只能透過下面兩個函式存取

-- 推播金鑰（由 push 函式第一次執行時自動產生，App 與會員都讀不到私鑰）
create table if not exists public.push_keys(
  id int primary key default 1 check (id = 1),
  public_key text not null,
  private_key text not null
);
alter table public.push_keys enable row level security;

create or replace function public.save_push_sub(p_endpoint text, p_p256dh text, p_auth text) returns void
language sql security definer set search_path = public as $$
  insert into public.push_subs(endpoint, user_id, p256dh, auth) values (p_endpoint, auth.uid(), p_p256dh, p_auth)
  on conflict (endpoint) do update set user_id = auth.uid(), p256dh = excluded.p256dh, auth = excluded.auth, created_at = now()
$$;
create or replace function public.drop_push_sub(p_endpoint text) returns void
language sql security definer set search_path = public as $$
  delete from public.push_subs where endpoint = p_endpoint and user_id = auth.uid()
$$;

-- 給 push 函式用：這則聯絡要通知誰、顯示什麼、未讀幾則（只有伺服器能呼叫）
create or replace function public.push_target(p_event bigint) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare e public.events; v_owner uuid; v_target text; v_kind text; v_name text; v_seen timestamptz; v_unread int;
begin
  select * into e from public.events where id = p_event and kind = 'contact' and created_at > now() - interval '10 minutes';
  if not found then return null; end if;
  if e.crew_id is not null then select owner_id, name into v_owner, v_target from public.crews where id = e.crew_id; v_kind := '工班';
  else select owner_id, title into v_owner, v_target from public.jobs where id = e.job_id; v_kind := '需求'; end if;
  if v_owner is null or v_owner = e.actor_id then return null; end if;
  select coalesce(nullif(name,''),'會員') into v_name from public.profiles where id = e.actor_id;
  select notify_seen_at into v_seen from public.profiles where id = v_owner;
  select count(*) into v_unread from (
    select distinct ev.actor_id, coalesce(ev.crew_id, ev.job_id), (ev.created_at at time zone 'Asia/Taipei')::date
      from public.events ev
      left join public.crews c on c.id = ev.crew_id
      left join public.jobs j on j.id = ev.job_id
     where ev.kind = 'contact' and ev.actor_id <> v_owner
       and (c.owner_id = v_owner or j.owner_id = v_owner)
       and ev.created_at > coalesce(v_seen, now() - interval '60 days')) x;
  return jsonb_build_object('user_id', v_owner, 'title', '1998 有人聯絡你',
    'body', v_name || ' 想聯絡你的' || v_kind || '「' || v_target || '」', 'unread', v_unread);
end $$;
revoke all on function public.push_target(bigint) from public, anon, authenticated;
grant execute on function public.push_target(bigint) to service_role;

-- 有人按了聯絡，就請 push 函式發通知
create or replace function public.notify_push() returns trigger
language plpgsql security definer set search_path = public, extensions as $$
begin
  if new.kind = 'contact' then
    perform net.http_post(
      url := 'https://ijgkjaeapejnblarxjry.supabase.co/functions/v1/push',
      body := jsonb_build_object('event_id', new.id),
      headers := '{"Content-Type":"application/json"}'::jsonb);
  end if;
  return new;
exception when others then return new;  -- 推播失敗不影響聯絡紀錄
end $$;
drop trigger if exists notify_push on public.events;
create trigger notify_push after insert on public.events for each row execute function public.notify_push();

-- ========== 資料表權限 ==========
-- 新版 Supabase 專案不會自動把資料表開放給 App，這裡明確授權（實際能看能改什麼仍由上面的 RLS 規則控管）
grant usage on schema public to anon, authenticated;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant usage, select on all sequences in schema public to authenticated;
grant execute on function public.is_admin() to anon, authenticated;
grant execute on function public.my_events() to authenticated;
grant execute on function public.admin_reset_password(text, text) to authenticated;
grant execute on function public.register_phone(text, text) to anon, authenticated;
grant execute on function public.touch() to authenticated;
grant execute on function public.admin_stats() to authenticated;
grant execute on function public.save_push_sub(text, text, text) to authenticated;
grant execute on function public.drop_push_sub(text) to authenticated;
-- 推播金鑰與訂閱只給伺服器，不開放給 App
revoke all on public.push_keys from anon, authenticated;
revoke all on public.push_subs from anon, authenticated;
grant all on public.push_keys, public.push_subs to service_role;
