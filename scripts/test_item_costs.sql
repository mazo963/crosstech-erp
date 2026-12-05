-- 品目ごとの外注費（複数の外注先）の検証（ローカルのみ）
\set ON_ERROR_STOP 1
insert into auth.users values ('00000000-0000-0000-0000-000000000001','admin@x'),('00000000-0000-0000-0000-000000000004','viewer@x') on conflict do nothing;
insert into public.staff (id, name, role, worker_code) values
  ('00000000-0000-0000-0000-000000000001','松田','admin','matsuda'),
  ('00000000-0000-0000-0000-000000000004','閲覧','viewer','other') on conflict do nothing;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001', false);

insert into vendors (name) values ('カナダ鋼材'), ('米田精密'), ('浜屋熱処理');
insert into customers (name) values ('外注費商事');
insert into projects (customer_id, title, status) select id, '外注費案件', 'ordered' from customers where name='外注費商事';
-- 数量10、販売単価10,000、自社の原価単価100（自社の原価 1,000）
insert into project_items (project_id, name, quantity, sale_unit_price, cost_unit_price) select id, 'プレートA', 10, 10000, 100 from projects where title='外注費案件';
select set_config('t.item', (select i.id::text from project_items i join projects p on p.id = i.project_id where p.title='外注費案件' and i.name='プレートA'), false);
insert into project_item_costs (project_item_id, line_no, vendor_id, process, basis, price, ordered_on, due_on)
select current_setting('t.item')::uuid, n, v.id, p, b, pr, '2026-12-01', '2026-12-10' from (values
  (1, 'カナダ鋼材', '材料', 'total', 8000), (2, '米田精密', 'ワイヤー加工', 'total', 25000), (3, '浜屋熱処理', '熱処理', 'unit', 450)) x(n, vn, p, b, pr)
join vendors v on v.name = x.vn;

do $$ declare r record; begin
  select string_agg(vendor_name || ':' || amount::bigint, ' / ' order by line_no) as s, sum(amount) as total into r from v_item_costs where project_item_id = current_setting('t.item')::uuid;
  if r.total <> 37500 or r.s <> 'カナダ鋼材:8000 / 米田精密:25000 / 浜屋熱処理:4500' then raise exception 'NG: 外注費の金額 % (合計 %)', r.s, r.total; end if;
  raise notice 'OK 1つの品目に外注先3社。合計の行はそのまま、単価の行は数量を掛ける（浜屋熱処理 450×10 = 4,500）';
end $$;

do $$ declare r record; s record; begin
  select * into r from v_item_progress where id = current_setting('t.item')::uuid;
  if r.own_cost_amount <> 1000 or r.vendor_cost_amount <> 37500 or r.cost_amount <> 38500 then raise exception 'NG: 原価 own=% vendor=% cost=%', r.own_cost_amount, r.vendor_cost_amount, r.cost_amount; end if;
  select * into s from v_project_summary where title = '外注費案件';
  if s.cost_amount <> 38500 or s.gross_profit <> 61500 then raise exception 'NG: 案件の原価・粗利 % / %', s.cost_amount, s.gross_profit; end if;
  raise notice 'OK 品目の原価 = 自社の原価 1,000 + 外注費 37,500 = 38,500。案件の粗利 61,500 に反映';
end $$;

-- 数量を変えると、単価の行だけ金額が変わる
update project_items set quantity = 20 where id = current_setting('t.item')::uuid;
do $$ declare t numeric; begin
  select sum(amount) into t from v_item_costs where project_item_id = current_setting('t.item')::uuid;
  if t <> 42000 then raise exception 'NG: 数量変更後の外注費 %（42,000のはず）', t; end if;
  raise notice 'OK 数量を20にすると、単価の行（熱処理）だけが 9,000 になり、外注費の合計は 42,000';
end $$;
update project_items set quantity = 10 where id = current_setting('t.item')::uuid;

-- 外注仕入（外注先の請求書）を記録して紐づけ、支払済みにする
do $$ declare pid uuid; r record; begin
  pid := record_cost_purchase((select id from project_item_costs where line_no = 2 and project_item_id = current_setting('t.item')::uuid), '2026-12-15', null, 'YN-1201');
  select * into r from v_item_costs where purchase_id = pid;
  if r.purchase_amount <> 25000 or r.vendor_invoice_no <> 'YN-1201' or r.paid_on is not null then raise exception 'NG: 外注仕入の記録 %', to_jsonb(r); end if;
  perform mark_purchase_paid(pid, '2026-12-31');
  select * into r from v_item_costs where purchase_id = pid;
  if r.paid_on <> '2026-12-31' then raise exception 'NG: 支払済み %', r.paid_on; end if;
  raise notice 'OK 外注仕入を記録（金額は外注費の 25,000 を既定に）、請求書番号を残し、支払済みにできる';
end $$;

-- 紐づいた行は、削除・外注先の変更・品目を外すことができない。紐づいていない行は削除できる
do $$ begin
  begin delete from project_item_costs where line_no = 2 and project_item_id = current_setting('t.item')::uuid; raise exception 'NG: 紐づいた行が削除できた';
  exception when others then if sqlerrm like 'NG:%' then raise; end if; end;
  begin update project_item_costs set vendor_id = (select id from vendors where name='カナダ鋼材') where line_no = 2 and project_item_id = current_setting('t.item')::uuid; raise exception 'NG: 外注先が変わった';
  exception when others then if sqlerrm like 'NG:%' then raise; end if; end;
  begin delete from project_items where id = current_setting('t.item')::uuid; raise exception 'NG: 品目が外せた';
  exception when others then if sqlerrm like 'NG:%' then raise; end if; end;
  delete from project_item_costs where line_no = 1 and project_item_id = current_setting('t.item')::uuid;
  if (select count(*) from project_item_costs where project_item_id = current_setting('t.item')::uuid) <> 2 then raise exception 'NG: 紐づいていない行が削除できない'; end if;
  begin perform record_cost_purchase((select id from project_item_costs where line_no = 2 and project_item_id = current_setting('t.item')::uuid), '2026-12-16'); raise exception 'NG: 二重に紐づけできた';
  exception when others then if sqlerrm like 'NG:%' then raise; end if; end;
  raise notice 'OK 外注仕入と紐づいた行は、削除・外注先の変更・品目を外すこと・二重の紐づけができない（紐づいていない行は削除できる）';
end $$;

-- 閲覧のみは読めるが、追加できない
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000004', false);
do $$ begin
  if (select count(*) from v_item_costs) = 0 then raise exception 'NG: 閲覧のみが外注費を読めない'; end if;
  begin insert into project_item_costs (project_item_id, vendor_id, price) select current_setting('t.item')::uuid, id, 1 from vendors limit 1; raise exception 'NG: 閲覧のみが追加できた';
  exception when insufficient_privilege or others then if sqlerrm like 'NG:%' then raise; end if; end;
  raise notice 'OK 閲覧のみの権限は、外注費を読めるが追加できない';
end $$;
