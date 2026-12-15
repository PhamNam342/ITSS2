import 'dart:math';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth.dart';
import '../../core/format.dart';
import '../../core/store.dart';
import '../../core/theme.dart';
import '../transactions/add_sheet.dart';
import '../transactions/transactions_page.dart';
import 'stats_section.dart';

/// S3 Dashboard (spec 12)
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool _byWeek = false; // xem số còn lại theo tuần hay tháng

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([store, auth]),
        builder: (context, _) {
          final s = store.summary;
          return Scaffold(
            appBar: AppBar(
              title: const Text('AnTâm Wallet'),
              actions: [
                if (auth.user?['demo_mode'] == true)
                  IconButton(
                      tooltip: 'Chế độ Demo',
                      icon: const Icon(Icons.science_outlined),
                      onPressed: () => context.go('/demo')),
                IconButton(
                    tooltip: 'Đồng cảnh ngộ',
                    icon: const Icon(Icons.forum_outlined),
                    onPressed: () => context.go('/community')),
                IconButton(
                    tooltip: 'Lịch sử',
                    icon: const Icon(Icons.receipt_long_outlined),
                    onPressed: () => context.go('/transactions')),
                IconButton(
                    tooltip: 'Cài đặt',
                    icon: const Icon(Icons.settings_outlined),
                    onPressed: () => context.go('/settings')),
              ],
            ),
            floatingActionButton: FloatingActionButton(
              tooltip: 'Ghi khoản chi',
              onPressed: () => showAddSheet(context),
              child: const Icon(Icons.add),
            ),
            body: s == null
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: store.refresh,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                      children: _content(context, s),
                    ),
                  ),
          );
        },
      );

  List<Widget> _content(BuildContext context, Json s) {
    final text = Theme.of(context).textTheme;
    final num total = s['budget_total'];
    final num spent = s[_byWeek ? 'week_spent' : 'spent_month'];
    final num limit = _byWeek ? s['week_budget'] : total;
    final num remaining = s[_byWeek ? 'week_remaining' : 'remaining_month'];
    final period = _byWeek ? 'tuần này' : 'tháng này';
    final categories = List<Json>.from(s['categories'])
        .where((c) => c['budget'] > 0 || c[_byWeek ? 'week_spent' : 'spent'] > 0)
        .toList();
    return [
      if (total == 0)
        Card(
          child: ListTile(
            leading: const Text('🌱', style: TextStyle(fontSize: 28)),
            title: const Text('Đặt ngân sách tháng để app tính giúp bạn nhé'),
            trailing: FilledButton(onPressed: () => context.go('/onboarding'), child: const Text('Bắt đầu')),
          ),
        ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('Tuần')),
            ButtonSegment(value: false, label: Text('Tháng')),
          ],
          selected: {_byWeek},
          onSelectionChanged: (v) => setState(() => _byWeek = v.first),
        ),
      ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(total == 0 ? 'Đã chi $period' : 'Còn lại $period', style: text.titleSmall),
            const SizedBox(height: 4),
            if (total == 0)
              Text(vnd(spent), style: _bigNumber(text))
            else if (remaining >= 0)
              Text(vnd(remaining), style: _bigNumber(text)?.copyWith(color: good))
            else // spec 13: không hiện số âm đỏ
              Text('Vượt ${vnd(remaining)} so với kế hoạch', style: text.headlineSmall?.copyWith(color: attention, fontWeight: FontWeight.w700)),
            if (total > 0) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: limit > 0 ? min(1, spent / limit) : 1,
                color: remaining < 0 ? attention : good,
                backgroundColor: Colors.black12,
                minHeight: 8,
                borderRadius: BorderRadius.circular(4),
              ),
              const SizedBox(height: 6),
              Text('Đã chi ${vnd(spent)} / ${vnd(limit)}${_byWeek ? ' (từ thứ Hai)' : ''}'),
            ],
          ]),
        ),
      ),
      ..._alerts(context, s),
      Row(children: [
        Expanded(child: _stat(context, '🛟', 'An toàn mỗi ngày', vnd(s['safe_per_day']), 'còn ${s['days_left']} ngày tới kỳ nhận tiền')),
        Expanded(
            child: _byWeek
                ? _stat(context, '🗓️', 'Tháng này đã chi', vnd(s['spent_month']), 'từ ngày 1')
                : _stat(context, '📆', 'Tuần này đã chi', vnd(s['spent_week']), 'từ thứ Hai')),
      ]),
      StatsSection(byWeek: _byWeek),
      Card(
        child: ListTile(
          leading: const Text('🌱', style: TextStyle(fontSize: 24)),
          title: const Text('Tổng kết tuần trước'),
          subtitle: const Text('Những điều bạn đã làm tốt'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.go('/review'),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: OutlinedButton.icon(
          icon: const Text('🌿'),
          label: const Text('Mình vừa có khoản chi bất ngờ'),
          onPressed: () => context.go('/quick-check'),
        ),
      ),
      Card(
        color: Color.alphaBlend(primary.withValues(alpha: 0.10), Colors.white),
        surfaceTintColor: Colors.transparent,
        child: ListTile(
          leading: const Text('🤝', style: TextStyle(fontSize: 28)),
          title: const Text('Đồng cảnh ngộ'),
          subtitle: const Text('Xem các bạn khác đã xoay xở thế nào khi chi tiêu chật'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.go('/community'),
        ),
      ),
      if (s['pending_count'] > 0)
        Card(
          child: ListTile(
            leading: const Text('🤔', style: TextStyle(fontSize: 24)),
            title: Text('Có ${s['pending_count']} khoản chưa rõ nhóm'),
            subtitle: const Text('Chạm để chọn nhóm, chỉ một chạm thôi'),
            onTap: () => context.go('/transactions'),
          ),
        ),
      if (categories.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 0, 8),
          child: Row(children: [
            Expanded(child: Text('Theo nhóm · $period', style: text.titleMedium)),
            TextButton(onPressed: () => context.go('/budgets'), child: const Text('Sửa hạn mức')),
          ]),
        ),
        for (final c in categories) _categoryBar(context, c),
      ],
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 0, 0),
        child: Row(children: [
          Expanded(child: Text('Gần đây', style: text.titleMedium)),
          TextButton(onPressed: () => context.go('/transactions'), child: const Text('Xem tất cả')),
        ]),
      ),
      if (store.recent.isEmpty)
        const Padding(padding: EdgeInsets.all(16), child: Text('Chưa có khoản nào. Bấm + để ghi khoản đầu tiên.')),
      for (final tx in store.recent) TxTile(tx: tx, onTap: () => context.go('/transactions')),
    ];
  }

  TextStyle? _bigNumber(TextTheme t) => t.displaySmall?.copyWith(fontWeight: FontWeight.w700);

  Widget _stat(BuildContext context, String icon, String label, String value, String sub) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$icon $label', style: Theme.of(context).textTheme.labelLarge),
            Text(value, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            Text(sub, style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
      );

  /// Nhắc nhẹ khi sắp vượt / đã vượt hạn mức tháng: màu cam, không đỏ (spec 13)
  List<Widget> _alerts(BuildContext context, Json s) {
    Widget card(String title, String target) => Card(
          color: Color.alphaBlend(attention.withValues(alpha: 0.15), Colors.white),
          surfaceTintColor: Colors.transparent,
          child: Column(children: [
            ListTile(
              leading: const Text('🌿', style: TextStyle(fontSize: 24)),
              title: Text(title),
              trailing: TextButton(onPressed: () => context.go(target), child: const Text('Điều chỉnh')),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 8, bottom: 4),
                child: TextButton.icon(
                  icon: const Icon(Icons.forum_outlined, size: 18),
                  label: const Text('Xem cách các bạn xoay xở'),
                  onPressed: () => context.go('/community?difficulty_type=over_budget'),
                ),
              ),
            ),
          ]),
        );
    String message(String name, num left) => left < 0
        ? '$name hơi vượt dự kiến ${vnd(left)}'
        : left == 0
            ? '$name vừa chạm hạn mức'
            : '$name sắp chạm hạn mức, còn ${vnd(left)}';
    return [
      if (s['alert'] != null) card(message('Tổng chi tháng', s['remaining_month']), '/budgets'),
      for (final c in s['categories'])
        if (c['alert'] != null)
          card(message(store.categoryName(c['category_id']), c['remaining']), '/budgets?category=${c['category_id']}'),
    ];
  }

  Widget _categoryBar(BuildContext context, Json c) {
    final num budget = c[_byWeek ? 'week_budget' : 'budget'], spent = c[_byWeek ? 'week_spent' : 'spent'];
    final num left = c[_byWeek ? 'week_remaining' : 'remaining'];
    final warn = budget > 0 && (left < 0 || (!_byWeek && c['alert'] != null));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('${store.categoryIcon(c['category_id'])} ${store.categoryName(c['category_id'])}')),
          Text(budget > 0 ? '${left < 0 ? 'vượt' : 'còn'} ${vnd(left)} / ${vnd(budget)}' : '${vnd(spent)} · chưa đặt ngân sách',
              style: Theme.of(context).textTheme.bodySmall),
        ]),
        const SizedBox(height: 4),
        LinearProgressIndicator(
          value: budget > 0 ? min(1, spent / budget) : 1,
          color: warn || budget == 0 ? attention : good,
          backgroundColor: Colors.black12,
          minHeight: 6,
          borderRadius: BorderRadius.circular(3),
        ),
      ]),
    );
  }
}
