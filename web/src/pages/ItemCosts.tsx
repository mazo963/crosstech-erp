import { useCallback, useEffect, useState } from "react";
import { supabase } from "../lib/supabase";
import { yen } from "../lib/format";
import { BASIS, type CostRow, costFromRow, costPayload, emptyCost } from "../lib/itemCosts";
import { PurchaseCell } from "./PurchaseCell";

type Opt = { id: string; name: string };

/** 品目の外注費（外注先を何社でも）。金額はDBが計算する（v_item_costs）。外注仕入と紐づいた行は、外注先の変更と削除ができない。 */
export function ItemCosts({ itemId, vendors, canWrite, onChanged }: { itemId: string; vendors: Opt[]; canWrite: boolean; onChanged: () => void }) {
  const [rows, setRows] = useState<CostRow[]>([]);
  const [saved, setSaved] = useState<CostRow[]>([]);
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<string | null>(null);

  const load = useCallback(async () => {
    const { data, error } = await supabase.from("v_item_costs").select("*").eq("project_item_id", itemId).order("line_no");
    if (error) return setMsg(error.message);
    const r = (data as Record<string, unknown>[]).map(costFromRow);
    setRows(r); setSaved(r);
  }, [itemId]);
  useEffect(() => { load(); }, [load]);

  const dirty = JSON.stringify(rows.map(({ amount: _a, ...x }) => x)) !== JSON.stringify(saved.map(({ amount: _a, ...x }) => x));
  const set = (i: number, k: keyof CostRow, v: string) => setRows(rows.map((r, n) => (n === i ? { ...r, [k]: v } : r)));
  const total = saved.reduce((s, r) => s + (r.amount ?? 0), 0);

  async function save() {
    setBusy(true); setMsg(null);
    try {
      const keep = new Set(rows.filter((r) => r.id).map((r) => r.id));
      for (const r of saved) if (r.id && !keep.has(r.id)) {
        const { error } = await supabase.from("project_item_costs").delete().eq("id", r.id);
        if (error) throw new Error(error.message);
      }
      for (const [i, r] of rows.entries()) {
        const p = costPayload({ ...r, line_no: i + 1 }, itemId);
        if (!p.ok) throw new Error(p.error);
        const { error } = r.id
          ? await supabase.from("project_item_costs").update(p.row).eq("id", r.id)
          : await supabase.from("project_item_costs").insert(p.row);
        if (error) throw new Error(error.message);
      }
      await load(); onChanged(); setMsg("外注費を保存しました");
    } catch (e) { setMsg(e instanceof Error ? e.message : String(e)); }
    setBusy(false);
  }

  const ro = !canWrite;
  return (
    <div className="costs stack">
      <div className="row"><strong>外注費</strong><span className="inactive">外注先を何社でも追加できます。合計＝この品目1行分の金額、単価＝数量を掛ける</span></div>
      {rows.map((r, i) => {
        const locked = !!r.purchase_id;
        return (
          <div key={r.id ?? `new${i}`} className="cost-row">
            <label>外注先<select value={r.vendor_id} onChange={(e) => set(i, "vendor_id", e.target.value)} disabled={ro || locked} aria-label="外注先">
              <option value="">（選ぶ）</option>{vendors.map((v) => <option key={v.id} value={v.id}>{v.name}</option>)}</select></label>
            <label>工程・内容<input value={r.process} onChange={(e) => set(i, "process", e.target.value)} disabled={ro} placeholder="材料・加工・熱処理など" aria-label="工程・内容" /></label>
            <label>金額の単位<select value={r.basis} onChange={(e) => set(i, "basis", e.target.value)} disabled={ro} aria-label="金額の単位">
              {Object.entries(BASIS).map(([v, t]) => <option key={v} value={v}>{t}</option>)}</select></label>
            <label>金額（円）<input type="number" min="0" step="1" value={r.price} onChange={(e) => set(i, "price", e.target.value)} disabled={ro} aria-label="金額" /></label>
            <label>発注日<input type="date" value={r.ordered_on} onChange={(e) => set(i, "ordered_on", e.target.value)} disabled={ro} aria-label="発注日" /></label>
            <label>納期<input type="date" value={r.due_on} onChange={(e) => set(i, "due_on", e.target.value)} disabled={ro} aria-label="納期" /></label>
            <div className="cost-amt"><span className="inactive">計算後の金額</span><strong>{r.id && r.amount != null ? yen(r.amount) : "保存後に表示"}</strong></div>
            <div className="cost-amt">{!ro && !locked && <button type="button" className="secondary" onClick={() => setRows(rows.filter((_, n) => n !== i))}>この外注先を外す</button>}</div>
            <div className="cost-pur"><span className="inactive">外注仕入</span><PurchaseCell c={r} canWrite={canWrite && !dirty} onDone={() => { load(); onChanged(); }} /></div>
          </div>
        );
      })}
      <div className="row wrap">
        {!ro && <button type="button" className="secondary" onClick={() => setRows([...rows, emptyCost(rows.length + 1)])}>外注先を追加</button>}
        {!ro && dirty && <button type="button" disabled={busy} onClick={save}>{busy ? "保存中…" : "外注費を保存"}</button>}
        <span>外注費の合計 {yen(total)}</span>
        {dirty && <span className="inactive">（未保存の変更があります。外注仕入の記録は保存してから）</span>}
      </div>
      {msg && <p className={msg.includes("保存しました") ? "" : "error"}>{msg}</p>}
    </div>
  );
}
