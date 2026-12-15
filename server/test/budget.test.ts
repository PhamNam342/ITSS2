import { test } from "node:test";
import assert from "node:assert/strict";
import { addDays, buildStats, computeSummary, daysLeft, quickCheck, shouldSuggest, vnToday, weeklyReview } from "../src/budget.ts";

test("weeklyReview: chỉ điểm tích cực, streak, huy hiệu", () => {
  const names = new Map([[1, "Ăn uống"], [5, "Mua sắm"]]);
  const monthBudget = new Map([["2026-11", 3_000_000], ["2026-10", 3_000_000]]); // ~700k/tuần
  const thisWeek = "2026-11-16";
  const rows = [
    { week: "2026-11-09", category_id: 1, spent: 300_000 }, { week: "2026-11-09", category_id: 5, spent: 100_000 },
    { week: "2026-11-02", category_id: 1, spent: 400_000 }, { week: "2026-11-02", category_id: 5, spent: 200_000 },
    { week: "2026-10-26", category_id: 1, spent: 900_000 }, // tuần vượt → streak dừng ở đây
  ];
  const r = weeklyReview({ thisWeek, rows, monthBudget, classified: 12, names });
  assert.deepEqual([r.week_start, r.week_end], ["2026-11-09", "2026-11-15"]);
  assert.deepEqual([r.total_out, r.prev_total_out, r.within_budget, r.streak_weeks], [400_000, 600_000, true, 2]);
  assert.ok(r.highlights.includes("Tuần qua bạn chi Mua sắm ít hơn tuần trước đó 50%."));
  assert.ok(r.highlights.includes("Tuần qua bạn chi Ăn uống ít hơn tuần trước đó 25%."));
  assert.ok(r.highlights.some((h) => h.includes("2 tuần liên tiếp")));
  assert.deepEqual(r.badges.filter((b) => b.earned).map((b) => b.code), ["streak_1", "classified_10"]);
  assert.ok(!r.highlights.some((h) => h.includes("-")));                      // không số âm

  const bad = weeklyReview({ thisWeek, rows: [{ week: "2026-11-09", category_id: 1, spent: 2_000_000 }], monthBudget, classified: 0, names });
  assert.deepEqual([bad.within_budget, bad.streak_weeks], [false, 0]);
  assert.deepEqual(bad.highlights, ["Tuần qua hơi nhiều khoản phát sinh. Tuần mới, bắt đầu lại nhẹ nhàng nhé."]);
  assert.equal(addDays("2026-12-28", 7), "2027-01-04");
});

test("quickCheck: 3 mức và nguồn số tiền hiện có", () => {
  const budgets = [
    { category_id: null, amount: 4_000_000, is_essential: false },
    { category_id: 1, amount: 2_000_000, is_essential: true },
    { category_id: 5, amount: 500_000, is_essential: false },
  ];
  const s = computeSummary(budgets, new Map([[1, 1_000_000], [5, 200_000]]), 10); // essential_left = 1.000.000
  assert.equal(quickCheck(s, 3_000_000, 0).level, "light");                       // (3tr − 1tr)/10 = 200k/ngày
  assert.equal(quickCheck(s, 1_300_000, 0).level, "medium");                       // 30k/ngày
  assert.equal(quickCheck(s, 900_000, 0).level, "support");                        // không đủ cho khoản cần thiết
  const fromMonth = quickCheck(s, null, 5_000_000);
  assert.deepEqual([fromMonth.basis, fromMonth.current], ["month", 3_800_000]);    // 5tr − 1,2tr đã chi
  const fromBudget = quickCheck(s, null, 0);
  assert.deepEqual([fromBudget.basis, fromBudget.current], ["budget", 2_800_000]);
  assert.deepEqual(fromBudget.adjustable.map((c) => c.category_id), [5]);          // chỉ nhóm không cần thiết
  assert.equal(quickCheck(s, 900_000, 0).per_day, 0);                             // không hiện số âm
});

test("shouldSuggest: khoản lớn, bất thường, vừa vượt ngân sách", () => {
  const budgets = [{ category_id: null, amount: 3_000_000, is_essential: false }];
  const ok = computeSummary(budgets, new Map([[1, 1_000_000]]), 10);
  assert.equal(shouldSuggest(600_000, ok, 50_000, 10, true), "big_expense");      // ≥ 20% ngân sách tháng
  assert.equal(shouldSuggest(200_000, ok, 50_000, 10, true), "unusual");          // ≥ 3× trung bình
  assert.equal(shouldSuggest(200_000, ok, 50_000, 3, true), null);                // < 5 giao dịch: chưa xét
  const over = computeSummary(budgets, new Map([[1, 3_100_000]]), 10);
  assert.equal(shouldSuggest(150_000, over, 500_000, 10, true), "over_budget");   // khoản này làm vượt
  assert.equal(shouldSuggest(50_000, over, 500_000, 10, true), null);             // đã vượt từ trước
});

test("vnToday: 23:30 ngày 30/11 giờ VN vẫn là tháng 11, 00:30 đã sang 1/12", () => {
  assert.deepEqual(vnToday(new Date("2026-11-30T16:30:00Z")), { y: 2026, m: 11, d: 30 });
  assert.deepEqual(vnToday(new Date("2026-11-30T17:30:00Z")), { y: 2026, m: 12, d: 1 });
});

test("daysLeft: tới ngày nhận tiền kế tiếp, không bao giờ 0", () => {
  assert.equal(daysLeft({ y: 2026, m: 11, d: 17 }, 1), 14);    // → 1/12
  assert.equal(daysLeft({ y: 2026, m: 11, d: 17 }, 17), 30);   // hôm nay nhận tiền → 17/12
  assert.equal(daysLeft({ y: 2026, m: 11, d: 17 }, 31), 13);   // tháng 11 chỉ có 30 ngày → 30/11
  assert.equal(daysLeft({ y: 2026, m: 11, d: 30 }, 31), 31);   // → 31/12
  assert.equal(daysLeft({ y: 2026, m: 12, d: 31 }, 5), 5);     // qua năm → 5/1/2027
  assert.equal(daysLeft({ y: 2027, m: 2, d: 27 }, 30), 1);     // tháng 2 → 28/2
});

test("computeSummary: an toàn mỗi ngày trừ phần cần thiết còn lại", () => {
  const budgets = [
    { category_id: null, amount: 3_000_000, is_essential: false },
    { category_id: 1, amount: 1_500_000, is_essential: true },   // ăn uống
    { category_id: 5, amount: 500_000, is_essential: false },    // mua sắm
  ];
  const s = computeSummary(budgets, new Map([[1, 500_000], [5, 700_000], [8, 100_000]]), 10);
  assert.equal(s.spent_month, 1_300_000);
  assert.equal(s.remaining_month, 1_700_000);
  assert.equal(s.essential_left, 1_000_000);
  assert.equal(s.safe_per_day, 70_000);                          // (1.700.000 − 1.000.000) / 10
  assert.deepEqual(s.categories.map((c) => c.category_id), [1, 5, 8]); // nhóm chưa đặt ngân sách vẫn hiện
  assert.equal(s.categories[1].remaining, -200_000);

  const over = computeSummary(budgets, new Map([[5, 3_500_000]]), 10);
  assert.equal(over.safe_per_day, 0);                            // vượt ngân sách → 0, không âm
});

test("computeSummary: còn lại theo tuần và mức nhắc sắp vượt / vượt", () => {
  const budgets = [
    { category_id: null, amount: 3_000_000, is_essential: false },
    { category_id: 1, amount: 1_500_000, is_essential: true },
    { category_id: 5, amount: 300_000, is_essential: false },
    { category_id: 6, amount: 300_000, is_essential: false },
  ];
  const s = computeSummary(budgets, new Map([[1, 1_200_000], [5, 310_000], [6, 100_000], [8, 50_000]]), 10,
    { spent: new Map([[1, 200_000]]), monthDays: 30 });
  assert.deepEqual([s.week_budget, s.week_spent, s.week_remaining], [700_000, 200_000, 500_000]);
  // nhóm 1: tuần 350k − 200k; nhóm 5 đã vượt cả tháng → tuần không thể "còn" tiền
  assert.deepEqual(s.categories.map((c) => c.week_remaining), [150_000, -10_000, 70_000, -50_000]);
  assert.deepEqual(s.categories.map((c) => c.alert), ["near", "over", null, null]); // đúng 80% là nhắc; chưa đặt thì không
  assert.equal(s.alert, null);
});

test("buildStats: theo ngày/nhóm, so với cùng thời điểm kỳ trước", () => {
  // Tuần này bắt đầu thứ Hai 2026-12-14, hôm nay thứ Tư 16/12
  const rows = [
    { day: "2026-12-14", category_id: 1, spent: 50_000 }, { day: "2026-12-16", category_id: 5, spent: 100_000 },
    { day: "2026-12-07", category_id: 1, spent: 80_000 }, { day: "2026-12-09", category_id: 1, spent: 20_000 },
    { day: "2026-12-12", category_id: 5, spent: 900_000 }, // thứ Bảy tuần trước: chưa tới thời điểm so sánh
  ];
  const s = buildStats({ period: "week", start: "2026-12-14", prevStart: "2026-12-07", today: "2026-12-16", rows });
  assert.deepEqual([s.total, s.prev_total, s.today_offset, s.days.length], [150_000, 100_000, 2, 7]);
  assert.deepEqual(s.days.map((d) => d.spent), [50_000, 0, 100_000, 0, 0, 0, 0]);
  assert.deepEqual(s.categories, [{ category_id: 5, spent: 100_000, prev: 0 }, { category_id: 1, spent: 50_000, prev: 100_000 }]);
  const m = buildStats({ period: "month", start: "2026-12-01", prevStart: "2026-11-01", today: "2026-12-15", rows: [] });
  assert.equal(m.days.length, 31);
});
