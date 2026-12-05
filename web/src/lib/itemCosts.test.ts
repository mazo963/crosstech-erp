// 実行: node --experimental-strip-types --test web/src/lib/itemCosts.test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { costFromRow, costPayload, emptyCost, purchaseState } from "./itemCosts.ts";

test("保存する値: 入力の確認と、空欄は null", () => {
  assert.deepEqual(costPayload({ ...emptyCost(1), price: "8000" }, "i1"), { ok: false, error: "1行目: 外注先を選んでください" });
  assert.deepEqual(costPayload({ ...emptyCost(2), vendor_id: "v1", price: "" }, "i1"), { ok: false, error: "2行目: 金額を0以上で入力してください" });
  assert.deepEqual(costPayload({ ...emptyCost(3), vendor_id: "v1", price: "-1" }, "i1"), { ok: false, error: "3行目: 金額を0以上で入力してください" });
  const r = costPayload({ ...emptyCost(1), vendor_id: "v1", process: " 熱処理 ", basis: "unit", price: "450", ordered_on: "2026-12-01" }, "i1");
  assert.deepEqual(r, { ok: true, row: { project_item_id: "i1", line_no: 1, vendor_id: "v1", process: "熱処理", basis: "unit", price: 450, ordered_on: "2026-12-01", due_on: null } });
});

test("DBの行から画面の行へ、外注仕入の状況", () => {
  const c = costFromRow({ id: "c1", line_no: 2, vendor_id: "v2", process: null, basis: "total", price: "25000.00", ordered_on: null, due_on: "2026-12-10", amount: "25000", purchase_id: null });
  assert.equal(c.price, "25000.00"); assert.equal(c.process, ""); assert.equal(c.amount, 25000); assert.equal(purchaseState(c), "未記録");
  const p = { ...c, purchase_id: "p1", purchased_on: "2026-12-15", purchase_amount: 25000, vendor_invoice_no: "YN-1201", paid_on: null };
  assert.equal(purchaseState(p), "仕入 2026-12-15 ¥25,000（請求書 YN-1201）　未払い");
  assert.equal(purchaseState({ ...p, paid_on: "2026-12-31" }), "仕入 2026-12-15 ¥25,000（請求書 YN-1201）　支払済 2026-12-31");
});
