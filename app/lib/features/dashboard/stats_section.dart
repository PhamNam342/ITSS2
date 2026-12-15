import 'dart:math';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/store.dart';
import '../../core/theme.dart';

// Không dùng đỏ (spec 13). Nhóm thứ 9 trở đi gộp chung màu xám.
const _palette = [
  Color(0xFF5B8DEF), Color(0xFF3CB179), Color(0xFFF2A65A), Color(0xFF8E7CC3),
  Color(0xFF4FC3C7), Color(0xFFE8B931), Color(0xFFD98BB5), Color(0xFF7A8CA5),
];
const _other = Color(0xFFB8BFCC);
const _weekdays = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];

/// Biểu đồ chi theo thời gian + theo nhóm, so với cùng thời điểm kỳ trước (task 10).
/// Chạm một nhóm → mở Lịch sử đã lọc sẵn nhóm đó.
class StatsSection extends StatefulWidget {
  const StatsSection({super.key, required this.byWeek});
  final bool byWeek;

  @override
  State<StatsSection> createState() => _StatsSectionState();
}

class _StatsSectionState extends State<StatsSection> {
  Json? _s;
  bool _failed = false;

  String get _period => widget.byWeek ? 'week' : 'month';

  @override
  void initState() {
    super.initState();
    store.addListener(_load); // có giao dịch mới → Store.refresh → tải lại biểu đồ
    _load();
  }

  @override
  void didUpdateWidget(StatsSection old) {
    super.didUpdateWidget(old);
    if (old.byWeek != widget.byWeek) {
      _s = null;
      _load();
    }
  }

  @override
  void dispose() {
    store.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final period = _period;
    try {
      final r = Json.from(await api('GET', '/api/stats?period=$period'));
      if (mounted && period == _period) setState(() { _s = r; _failed = false; });
    } catch (_) {
      if (mounted && _s == null) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    if (s == null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Center(child: _failed ? const Text('Chưa tải được biểu đồ, kéo xuống để thử lại nhé.') : const CircularProgressIndicator()),
      );
    }
    final text = Theme.of(context).textTheme;
    final num total = s['total'], prev = s['prev_total'];
    final label = widget.byWeek ? 'tuần' : 'tháng';
    final cats = List<Json>.from(s['categories']).where((c) => c['spent'] > 0).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Chi theo ngày', style: text.titleMedium),
            const SizedBox(height: 4),
            Text(vnd(total), style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            Text(_compare(total, prev, label), style: text.bodyMedium?.copyWith(color: _compareColor(total, prev))),
            const SizedBox(height: 16),
            _DailyBars(days: List<Json>.from(s['days']), todayOffset: s['today_offset'], byWeek: widget.byWeek),
          ]),
        ),
      ),
      if (cats.isNotEmpty)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Chi theo nhóm', style: text.titleMedium),
              const SizedBox(height: 12),
              _stack(cats, total),
              const SizedBox(height: 8),
              for (var i = 0; i < cats.length; i++) _row(context, i, cats[i], total),
            ]),
          ),
        ),
    ]);
  }

  // Không nói "tăng/âm"; hơn kỳ trước chỉ nêu nhẹ, màu cam (spec 13)
  String _compare(num total, num prev, String label) {
    if (prev <= 0) return total > 0 ? 'Chưa có số $label trước để so sánh' : 'Chưa có khoản chi nào $label này';
    final diff = (total - prev).abs();
    if (diff == 0) return 'Bằng cùng kỳ $label trước';
    return total < prev
        ? 'Ít hơn cùng kỳ $label trước ${vnd(diff)} 🌿'
        : 'Nhiều hơn cùng kỳ $label trước ${vnd(diff)}';
  }

  Color? _compareColor(num total, num prev) => prev <= 0 ? null : (total <= prev ? good : attention);

  Color _color(int i) => i < _palette.length ? _palette[i] : _other;

  Widget _stack(List<Json> cats, num total) => ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(
          height: 14,
          child: Row(children: [
            for (var i = 0; i < cats.length; i++)
              Expanded(flex: max(1, (cats[i]['spent'] as num).round()), child: ColoredBox(color: _color(i))),
          ]),
        ),
      );

  Widget _row(BuildContext context, int i, Json c, num total) {
    final num spent = c['spent'], prev = c['prev'];
    final id = c['category_id'];
    final pct = total > 0 ? (spent / total * 100).round() : 0;
    final text = Theme.of(context).textTheme;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => context.go('/transactions?range=$_period${id != null ? '&category=$id' : ''}'),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: _color(i), shape: BoxShape.circle)),
          const SizedBox(width: 10),
          Text(store.categoryIcon(id), style: const TextStyle(fontSize: 22)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(store.categoryName(id)),
              Text(
                prev <= 0 ? '$pct% tổng chi' : (spent <= prev ? '$pct% · ít hơn kỳ trước ${vnd(prev - spent)}' : '$pct% · nhiều hơn kỳ trước ${vnd(spent - prev)}'),
                style: text.bodySmall?.copyWith(color: prev > 0 && spent <= prev ? good : null),
              ),
            ]),
          ),
          Text(vnd(spent), style: text.titleMedium),
          const Icon(Icons.chevron_right, size: 20),
        ]),
      ),
    );
  }
}

class _DailyBars extends StatelessWidget {
  const _DailyBars({required this.days, required this.todayOffset, required this.byWeek});
  final List<Json> days;
  final int todayOffset;
  final bool byWeek;

  @override
  Widget build(BuildContext context) {
    final peak = days.fold<num>(0, (a, d) => max(a, d['spent'] as num));
    const chartHeight = 96.0;
    return Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      for (var i = 0; i < days.length; i++)
        Expanded(
          child: Tooltip(
            message: '${(days[i]['date'] as String).substring(8)}/${(days[i]['date'] as String).substring(5, 7)}: ${vnd(days[i]['spent'])}',
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: byWeek ? 4 : 1),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  height: peak > 0 ? max(3.0, chartHeight * (days[i]['spent'] as num) / peak) : 3,
                  decoration: BoxDecoration(
                    color: i > todayOffset ? Colors.black12 : (days[i]['spent'] > 0 ? (i == todayOffset ? primary : primary.withValues(alpha: 0.55)) : Colors.black12),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: 14,
                  child: (byWeek || i == 0 || (i + 1) % 5 == 0)
                      ? Text(
                          byWeek ? _weekdays[i % 7] : '${i + 1}',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.visible,
                          style: TextStyle(fontSize: 10, fontWeight: i == todayOffset ? FontWeight.w700 : null),
                        )
                      : null,
                ),
              ]),
            ),
          ),
        ),
    ]);
  }
}
