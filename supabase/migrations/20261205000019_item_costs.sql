-- =====================================================================
-- 品目ごとの外注費（1つの品目に、外注先を何社でも）
--   例: プレートA → カナダ鋼材（材料）8,000円 / 米田精密（加工）25,000円 / 浜屋熱処理（熱処理）4,500円
--   * 金額は行ごとに「合計（この品目1行分）」か「単価（数量を掛ける）」を選ぶ（basis）
--   * 品目の原価 = 外注費の合計 + 自社の原価（自社の原価単価 × 数量）。粗利の計算に使う
--   * 外注仕入（外注先から届いた請求書）と紐づけ、支払済みかを見られる（purchases）
--   * 金額の計算はDBで行う（v_item_costs）。画面では計算しない
--   project_items.vendor_id（外注先を1社だけ持つ古い列）は使わない。互換のため残す
-- =====================================================================
create table public.project_item_costs (
  id               uuid primary key default gen_random_uuid(),
  project_item_id  uuid not null references public.project_items(id) on delete cascade,
  line_no          integer not null default 1,
  vendor_id        uuid not null references public.vendors(id),
  process          text,                                   -- 工程・内容（材料・加工・熱処理など）
  basis            text not null default 'total' check (basis in ('total', 'unit')),  -- total=この品目1行分の合計 / unit=1個あたり
  price            numeric(14,2) not null default 0 check (price >= 0),
  ordered_on       date,                                   -- 発注日
  due_on           date,                                   -- 納期（戻りの予定日）
  purchase_id      uuid references public.purchases(id),  -- 外注仕入（外注先の請求書）
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);
create index on public.project_item_costs (project_item_id);
create index on public.project_item_costs (vendor_id);
create trigger trg_project_item_costs_updated before update on public.project_item_costs
  for each row execute function public.tg_set_updated_at();

-- 外注仕入と紐づいた行は、外注先・紐づけの変更と削除をしない（品目を外すことも含めて止める）
create function public.tg_item_costs_guard() returns trigger language plpgsql as $$
begin
  if tg_op = 'DELETE' then
    if old.purchase_id is not null then raise exception '外注仕入と紐づいた外注費は削除できません（品目も外せません）'; end if;
    return old;
  end if;
  if old.purchase_id is not null and (new.purchase_id is distinct from old.purchase_id or new.vendor_id <> old.vendor_id) then
    raise exception '外注仕入と紐づいた外注費の、外注先と紐づけは変更できません';
  end if;
  return new;
end $$;
create trigger trg_item_costs_guard before update or delete on public.project_item_costs
  for each row execute function public.tg_item_costs_guard();

alter table public.project_item_costs enable row level security;
revoke all on public.project_item_costs from anon;
create policy project_item_costs_select on public.project_item_costs for select to authenticated using (public.is_staff());
create policy project_item_costs_insert on public.project_item_costs for insert to authenticated with check (public.can_write());
create policy project_item_costs_update on public.project_item_costs for update to authenticated using (public.can_write()) with check (public.can_write());
create policy project_item_costs_delete on public.project_item_costs for delete to authenticated using (public.can_write());

-- 外注費の一覧（金額はここで計算する）
create view public.v_item_costs with (security_invoker = true) as
select
  c.id, c.project_item_id, i.project_id, c.line_no, c.vendor_id, v.name as vendor_name, c.process, c.basis, c.price,
  case c.basis when 'unit' then floor(i.quantity * c.price) else floor(c.price) end as amount,
  c.ordered_on, c.due_on, c.purchase_id,
  pu.purchased_on, pu.amount as purchase_amount, pu.vendor_invoice_no, pu.paid_on,
  c.created_at, c.updated_at
from public.project_item_costs c
join public.project_items i on i.id = c.project_item_id
join public.vendors v on v.id = c.vendor_id
left join public.purchases pu on pu.id = c.purchase_id;

-- 品目の進捗: 原価 = 自社の原価 + 外注費の合計（列は末尾に追加。既存の列の順は変えない）
create or replace view public.v_item_progress with (security_invoker = true) as
select
  i.id, i.project_id, i.line_no, i.product_no, i.customer_part_no, i.name, i.spec, i.vendor_id, i.quantity, i.unit,
  i.cost_unit_price, i.sale_unit_price, i.due_date, i.juchu_completed_at, i.juchu_shipped_date, i.juchu_synced_at,
  i.created_at, i.updated_at,
  p.project_no,
  p.customer_id,
  p.status as project_status,
  floor(i.quantity * i.sale_unit_price)  as sale_amount,
  floor(i.quantity * i.cost_unit_price) + coalesce(vc.vendor_cost, 0) as cost_amount,
  coalesce(d.delivered_qty, 0)           as delivered_qty,
  i.quantity - coalesce(d.delivered_qty, 0) as remaining_qty,
  coalesce(b.invoiced_qty, 0)            as invoiced_qty,
  i.tax_category,
  floor(i.quantity * i.cost_unit_price)  as own_cost_amount,
  coalesce(vc.vendor_cost, 0)            as vendor_cost_amount
from public.project_items i
join public.projects p on p.id = i.project_id
left join lateral (
  select sum(case c.basis when 'unit' then floor(i.quantity * c.price) else floor(c.price) end) as vendor_cost
    from public.project_item_costs c where c.project_item_id = i.id
) vc on true
left join lateral (
  select sum(dl.quantity) as delivered_qty
    from public.delivery_lines dl join public.deliveries dv on dv.id = dl.delivery_id
   where dl.project_item_id = i.id and not dv.voided
) d on true
left join lateral (
  select sum(il.quantity) as invoiced_qty
    from public.invoice_lines il
    join public.invoices inv on inv.id = il.invoice_id and inv.status <> 'void'
    join public.delivery_lines dl on dl.id = il.delivery_line_id
   where dl.project_item_id = i.id
) b on true;

-- 外注仕入（外注先から届いた請求書）を記録して、外注費の行と紐づける
create function public.record_cost_purchase(p_cost_id uuid, p_purchased_on date, p_amount numeric default null, p_vendor_invoice_no text default null)
returns uuid language plpgsql as $$
declare c record; v_id uuid; v_amount numeric;
begin
  if not public.can_write() then raise exception '外注仕入を記録する権限がありません'; end if;
  select * into c from public.v_item_costs where id = p_cost_id;
  if not found then raise exception '外注費が見つかりません'; end if;
  if c.purchase_id is not null then raise exception 'この外注費は、すでに外注仕入と紐づいています'; end if;
  v_amount := coalesce(p_amount, c.amount);
  if v_amount < 0 or v_amount <> floor(v_amount) then raise exception '金額は0以上の円単位で入力してください'; end if;
  insert into public.purchases (vendor_id, project_item_id, purchased_on, description, quantity, unit_price, amount, vendor_invoice_no)
  values (c.vendor_id, c.project_item_id, coalesce(p_purchased_on, current_date),
          coalesce(nullif(c.process, ''), '外注費'), 1, v_amount, v_amount, nullif(btrim(coalesce(p_vendor_invoice_no, '')), ''))
  returning id into v_id;
  update public.project_item_costs set purchase_id = v_id where id = p_cost_id;
  return v_id;
end $$;

-- 外注仕入を支払済みにする（支払日を記録。取り消しはしない）
create function public.mark_purchase_paid(p_purchase_id uuid, p_paid_on date default current_date)
returns void language plpgsql as $$
begin
  if not public.can_write() then raise exception '支払を記録する権限がありません'; end if;
  update public.purchases set paid_on = coalesce(p_paid_on, current_date) where id = p_purchase_id and paid_on is null;
  if not found then raise exception '外注仕入が見つからないか、すでに支払済みです'; end if;
end $$;

revoke all on public.v_item_costs from anon;
grant select on public.v_item_costs, public.v_item_progress to authenticated;
revoke execute on function public.record_cost_purchase(uuid, date, numeric, text), public.mark_purchase_paid(uuid, date) from public, anon;
grant execute on function public.record_cost_purchase(uuid, date, numeric, text), public.mark_purchase_paid(uuid, date) to authenticated;
