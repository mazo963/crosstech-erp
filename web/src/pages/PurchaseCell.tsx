import { useState } from "react";
import { supabase } from "../lib/supabase";
import { type CostRow, purchaseState } from "../lib/itemCosts";

const today = () => new Date(Date.now() + 9 * 3600_000).toISOString().slice(0, 10);

/** 外注費の行の「外注仕入」欄: 外注先の請求書を記録して紐づける → 支払済みにする。 */
export function PurchaseCell({ c, canWrite, onDone }: { c: CostRow; canWrite: boolean; onDone: () => void }) {
  const [open, setOpen] = useState(false);
  const [f, setF] = useState({ date: today(), amount: "", inv: "", paid: today() });
  const [err, setErr] = useState<string | null>(null);
  const run = async (fn: string, args: Record<string, unknown>) => {
    setErr(null);
    const { error } = await supabase.rpc(fn, args);
    if (error) return setErr(error.message);
    setOpen(false); onDone();
  };
  if (!c.id) return <span className="inactive">保存後に記録できます</span>;
  return (
    <div className="stack">
      <span>{purchaseState(c)}</span>
      {canWrite && !c.purchase_id && !open && <button type="button" className="secondary" onClick={() => { setF({ ...f, amount: String(c.amount ?? "") }); setOpen(true); }}>外注仕入を記録</button>}
      {canWrite && !c.purchase_id && open && (
        <div className="stack">
          <label>外注先の請求日<input type="date" value={f.date} onChange={(e) => setF({ ...f, date: e.target.value })} /></label>
          <label>請求額（円）<input type="number" min="0" step="1" value={f.amount} onChange={(e) => setF({ ...f, amount: e.target.value })} /></label>
          <label>外注先の請求書番号<input value={f.inv} onChange={(e) => setF({ ...f, inv: e.target.value })} /></label>
          <div className="row wrap">
            <button type="button" onClick={() => run("record_cost_purchase", { p_cost_id: c.id, p_purchased_on: f.date, p_amount: f.amount === "" ? null : Number(f.amount), p_vendor_invoice_no: f.inv })}>記録</button>
            <button type="button" className="secondary" onClick={() => setOpen(false)}>キャンセル</button>
          </div>
        </div>
      )}
      {canWrite && c.purchase_id && !c.paid_on && (
        <div className="row wrap">
          <input type="date" value={f.paid} onChange={(e) => setF({ ...f, paid: e.target.value })} aria-label="支払日" />
          <button type="button" className="secondary" onClick={() => run("mark_purchase_paid", { p_purchase_id: c.purchase_id, p_paid_on: f.paid })}>支払済みにする</button>
        </div>
      )}
      {err && <p className="error">{err}</p>}
    </div>
  );
}
