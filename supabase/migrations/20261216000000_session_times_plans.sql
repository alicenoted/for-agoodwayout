-- 2026-12 第一階段測試回饋：
-- 1. 每一場分開記開始時間、結束時間（time_text 仍保留，由後端組成「14:00–16:30」給通知和舊畫面用）
-- 2. 方案改成「名稱＋價格」：plans = [{"name": "...", "price": 1450}, ...]；沒有方案時為 null，用 price

alter table public.activities
  add column start_time text check (start_time is null or start_time ~ '^\d{2}:\d{2}$'),
  add column end_time   text check (end_time   is null or end_time   ~ '^\d{2}:\d{2}$'),
  add column plans      jsonb check (plans is null or jsonb_typeof(plans) = 'array');

-- 時間：把舊的 time_text 拆成開始／結束（例如「14:00–16:30」「19:00-22:00」「14:00」）
update public.activities
set start_time = lpad(m[1], 2, '0') || ':' || m[2],
    end_time   = case when m[3] is not null then lpad(m[3], 2, '0') || ':' || m[4] end
from (
  select id, regexp_match(time_text, '^\s*(\d{1,2}):(\d{2})\s*(?:[–~\-－～至]\s*(\d{1,2}):(\d{2}))?\s*$') as m
  from public.activities
) t
where t.id = activities.id and t.m is not null;

-- 方案：舊的 options（一行一個名稱）轉成 plans。名稱保持原樣（已接龍的人選的就是這個名稱）；
-- 價格從名稱裡的數字取（例如「小油畫體驗（$1,450）」→ 1450），找不到數字就用活動原本的價格
update public.activities a
set plans = (
  select jsonb_agg(jsonb_build_object(
           'name', o.name,
           'price', coalesce(
             nullif(replace((regexp_match(o.name, '\$\s*([0-9][0-9,]*)'))[1], ',', ''), '')::int,
             nullif(replace((regexp_match(o.name, '([0-9][0-9,]*)'))[1], ',', ''), '')::int,
             a.price)
         ) order by o.ord)
  from unnest(string_to_array(a.options, E'\n')) with ordinality as o(name, ord)
  where btrim(o.name) <> ''
)
where a.options is not null and btrim(a.options) <> '';

-- 同一個活動名稱在同一天、同一個開始時間不能有兩場（複製後沒改時間、或「＋加一個日期」重複）
-- 由後端檢查（舊資料可能已經有重複，所以不加資料庫限制）
create index activities_title_date_idx on public.activities (title, event_date);
