// 品目ごとの外注費（project_item_costs / v_item_costs）。金額の計算はDB（v_item_costs）で行い、画面では入力値を送るだけ。
export type CostRow = {
  id?: string; line_no: number; vendor_id: string; process: string; basis: "total" | "unit"; price: string;
  ordered_on: string; due_on: string;
  // 以下はDB（v_item_costs）からの表示用
  amount?: number; purchase_id?: string | null; purchased_on?: string | null; purchase_amount?: number | null;
  vendor_invoice_no?: string | null; paid_on?: string | null;
};

export const BASIS: Record<CostRow["basis"], string> = { total: "合計（この品目1行分）", unit: "単価（数量を掛ける）" };

export const emptyCost = (line_no: number): CostRow => ({ line_no, vendor_id: "", process: "", basis: "total", price: "", ordered_on: "", due_on: "" });

export function costFromRow(r: Record<string, unknown>): CostRow {
  const s = (v: unknown) => (v == null ? "" : String(v));
  return {
    id: s(r.id), line_no: Number(r.line_no), vendor_id: s(r.vendor_id), process: s(r.process), basis: r.basis === "unit" ? "unit" : "total",
    price: s(r.price), ordered_on: s(r.ordered_on), due_on: s(r.due_on), amount: Number(r.amount),
    purchase_id: (r.purchase_id as string) ?? null, purchased_on: (r.purchased_on as string) ?? null,
    purchase_amount: r.purchase_amount == null ? null : Number(r.purchase_amount), vendor_invoice_no: (r.vendor_invoice_no as string) ?? null,
    paid_on: (r.paid_on as string) ?? null,
  };
}

/** 保存する値（DBの列）。入力の誤りがあれば、その説明を返す。 */
export function costPayload(c: CostRow, itemId: string): { ok: true; row: Record<string, unknown> } | { ok: false; error: string } {
  if (!c.vendor_id) return { ok: false, error: `${c.line_no}行目: 外注先を選んでください` };
  const price = Number(c.price);
  if (c.price.trim() === "" || !Number.isFinite(price) || price < 0) return { ok: false, error: `${c.line_no}行目: 金額を0以上で入力してください` };
  const nul = (v: string) => (v.trim() === "" ? null : v.trim());
  return { ok: true, row: {
    project_item_id: itemId, line_no: c.line_no, vendor_id: c.vendor_id, process: nul(c.process), basis: c.basis, price,
    ordered_on: nul(c.ordered_on), due_on: nul(c.due_on),
  } };
}

/** 外注仕入の状況の表示。 */
export function purchaseState(c: CostRow): string {
  if (!c.purchase_id) return "未記録";
  const amt = c.purchase_amount == null ? "" : ` ¥${c.purchase_amount.toLocaleString("ja-JP")}`;
  const inv = c.vendor_invoice_no ? `（請求書 ${c.vendor_invoice_no}）` : "";
  return `仕入 ${c.purchased_on ?? ""}${amt}${inv}　${c.paid_on ? `支払済 ${c.paid_on}` : "未払い"}`;
}
