import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/store.dart';
import '../../core/theme.dart';

/// S14 Hạn mức: sửa từng nhóm, chuyển ngân sách giữa các nhóm.
/// [focus]: nhóm vừa được nhắc "sắp vượt" → mở sẵn bảng chuyển tiền vào nhóm đó.
class BudgetsPage extends StatefulWidget {
  const BudgetsPage({super.key, this.focus, this.fromCommunity = false});
  final int? focus;

  /// Vào từ nút "Áp dụng vào ngân sách" của một giải pháp cộng đồng → mở sẵn bảng điều chỉnh
  final bool fromCommunity;

  @override
  State<BudgetsPage> createState() => _BudgetsPageState();
}

/// "Phần chưa chia" (tổng − các nhóm) cũng là một nguồn chuyển được
const _free = 0;

class _BudgetsPageState extends State<BudgetsPage> {
  int _total = 0;
  final _limits = <int, int>{};
  final _essential = <int, bool>{};
  bool _loading = true;
  String? _error;

  int get _unallocated => _total - _limits.values.fold(0, (a, b) => a + b);

  Json? _stat(int id) =>
      List<Json>.from(store.summary?['categories'] ?? const []).where((c) => c['category_id'] == id).firstOrNull;
  int _spent(int id) => ((_stat(id)?['spent'] ?? 0) as num).round();
  int _limit(int id) => _limits[id] ?? 0;

  /// Số tiền lấy đi được mà không làm nguồn bị vượt
  int _spare(int id) => max(0, id == _free ? _unallocated : _limit(id) - _spent(id));

  String _name(int id) => id == _free ? '💼 Phần chưa chia' : '${store.categoryIcon(id)} ${store.categoryName(id)}';

  @override
  void initState() {
    super.initState();
    _load(openFocus: true);
  }

  Future<void> _load({bool openFocus = false}) async {
    try {
      await store.refresh();
      final budgets = List<Json>.from(await api('GET', '/api/budgets'));
      if (!mounted) return;
      setState(() {
        _total = 0;
        _limits.clear();
        _essential.clear();
        for (final b in budgets) {
          final id = b['category_id'] as int?;
          final amount = (b['amount'] as num).round();
          if (id == null) {
            _total = amount;
          } else {
            _limits[id] = amount;
            _essential[id] = b['is_essential'] as bool;
          }
        }
        _loading = false;
        _error = null;
      });
      final focus = widget.focus;
      if (openFocus && focus != null && _total > 0 && store.category(focus) != null) {
        _transfer(to: focus);
      } else if (openFocus && widget.fromCommunity && _total > 0) {
        _transfer();
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _put(int total, Map<int, int> limits, Map<int, bool> essential, String done) async {
    try {
      await api('PUT', '/api/budgets', {
        'total': total,
        'categories': [
          for (final e in limits.entries)
            if (e.value > 0) {'category_id': e.key, 'amount': e.value, 'is_essential': essential[e.key] ?? false},
        ],
      });
      await _load();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _editTotal() async {
    final r = await showDialog<(int, bool)>(
      context: context,
      builder: (_) => _AmountDialog(title: 'Tổng ngân sách tháng', amount: _total),
    );
    if (r == null || r.$1 <= 0) return;
    await _put(r.$1, _limits, _essential, 'Đã cập nhật tổng ngân sách 🌿');
  }

  Future<void> _editCategory(int id) async {
    final isDefault = (store.category(id)?['default_essential'] ?? false) as bool;
    final r = await showDialog<(int, bool)>(
      context: context,
      builder: (_) => _AmountDialog(
        title: _name(id),
        amount: _limit(id),
        essential: _essential[id] ?? isDefault,
        helper: 'Tháng này đã chi ${vnd(_spent(id))}. Để 0 nếu không đặt hạn mức.',
      ),
    );
    if (r == null) return;
    await _put(_total, {..._limits, id: r.$1}, {..._essential, id: r.$2}, 'Đã cập nhật hạn mức 🌿');
  }

  Future<void> _transfer({int? to}) async {
    final ids = [for (final c in store.budgetCategories) c['id'] as int];
    final r = await showModalBottomSheet<(int, int, int)>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _TransferSheet(
        sources: [
          for (final id in [_free, ...ids])
            if (_spare(id) > 0 && id != to) (id, '${_name(id)} · còn ${vnd(_spare(id))}', _spare(id)),
        ],
        targets: [for (final id in ids) (id, _name(id))],
        to: to,
        suggest: to == null ? 0 : max(0, _spent(to) - _limit(to)), // đã vượt → gợi ý đúng phần thiếu
      ),
    );
    if (r == null) return;
    final (from, target, amount) = r;
    final limits = {..._limits, target: _limit(target) + amount};
    if (from != _free) limits[from] = _limit(from) - amount;
    final essential = {..._essential};
    essential.putIfAbsent(target, () => (store.category(target)?['default_essential'] ?? false) as bool);
    // Tổng tháng giữ nguyên: chỉ chia lại giữa các nhóm
    await _put(_total, limits, essential, 'Đã chuyển ${vnd(amount)} sang ${store.categoryName(target)} 🌿');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Hạn mức từng nhóm')),
        body: _loading
            ? Center(child: _error == null ? const CircularProgressIndicator() : Text(_error!))
            : ListView(padding: const EdgeInsets.all(16), children: _content()),
      );

  List<Widget> _content() {
    if (_total == 0) {
      return [
        const Text('Bạn chưa đặt ngân sách cho tháng này.'),
        const SizedBox(height: 12),
        FilledButton(onPressed: () => context.go('/onboarding'), child: const Text('Đặt ngân sách')),
      ];
    }
    final free = _unallocated;
    final sum = store.summary;
    final num left = sum?['remaining_month'] ?? 0;
    final text = Theme.of(context).textTheme;
    return [
      if (widget.fromCommunity)
        Card(
          color: Color.alphaBlend(primary.withValues(alpha: 0.10), Colors.white),
          surfaceTintColor: Colors.transparent,
          child: const ListTile(
            leading: Text('🤝', style: TextStyle(fontSize: 24)),
            title: Text('Áp dụng giải pháp từ cộng đồng'),
            subtitle: Text('Chuyển bớt hạn mức từ nhóm linh hoạt sang nhóm đang cần, rồi xem số tiền còn lại bên dưới.'),
          ),
        ),
      if (sum != null)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(left >= 0 ? 'Tháng này còn' : 'Tháng này hơi vượt', style: text.titleSmall),
              Text(vnd(left), style: text.displaySmall?.copyWith(fontWeight: FontWeight.w700, color: left >= 0 ? good : attention)),
              Text('còn ${sum['days_left']} ngày tới kỳ nhận tiền · an toàn mỗi ngày ${vnd(sum['safe_per_day'])}'),
            ]),
          ),
        ),
      Card(
        child: ListTile(
          title: Text('Tổng tháng ${vnd(_total)}'),
          subtitle: Text(
            free >= 0 ? 'Chưa chia ${vnd(free)}' : 'Các nhóm đang nhiều hơn tổng ${vnd(free)}',
            style: TextStyle(color: free >= 0 ? null : attention),
          ),
          trailing: const Icon(Icons.edit_outlined),
          onTap: _editTotal,
        ),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        icon: const Icon(Icons.swap_horiz),
        label: const Text('Chuyển ngân sách giữa các nhóm'),
        onPressed: _transfer,
      ),
      const SizedBox(height: 8),
      for (final c in store.budgetCategories) _row(c['id'] as int),
    ];
  }

  Widget _row(int id) {
    final limit = _limit(id), spent = _spent(id);
    final alert = _stat(id)?['alert'];
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      title: Text('${_name(id)}${_essential[id] == true ? ' · cần thiết' : ''}'),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(limit == 0
            ? 'Chưa đặt hạn mức · đã chi ${vnd(spent)}'
            : 'Đã chi ${vnd(spent)} / ${vnd(limit)} · ${spent > limit ? 'vượt' : 'còn'} ${vnd(limit - spent)}'),
        if (limit > 0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: LinearProgressIndicator(
              value: min(1, spent / limit),
              color: alert == null ? good : attention,
              backgroundColor: Colors.black12,
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
      ]),
      trailing: const Icon(Icons.edit_outlined, size: 20),
      onTap: () => _editCategory(id),
    );
  }
}

/// Nhập một số tiền; có thêm công tắc "Cần thiết" khi [essential] khác null.
class _AmountDialog extends StatefulWidget {
  const _AmountDialog({required this.title, required this.amount, this.essential, this.helper});
  final String title;
  final int amount;
  final bool? essential;
  final String? helper;

  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  late final _amount = TextEditingController(text: widget.amount > 0 ? '${widget.amount}' : '');
  late bool _essential = widget.essential ?? false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, (int.tryParse(_amount.text) ?? 0, _essential));

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: _amount,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(12)],
            decoration: InputDecoration(
                labelText: 'Hạn mức', suffixText: 'đ', helperText: widget.helper, helperMaxLines: 3),
            onSubmitted: (_) => _done(),
          ),
          if (widget.essential != null)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Cần thiết'),
              subtitle: const Text('Khoản khó cắt, app luôn giữ phần này'),
              value: _essential,
              onChanged: (v) => setState(() => _essential = v),
            ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Thôi')),
          FilledButton(onPressed: _done, child: const Text('Lưu')),
        ],
      );
}

/// Trả về (từ nhóm, sang nhóm, số tiền)
class _TransferSheet extends StatefulWidget {
  const _TransferSheet({required this.sources, required this.targets, this.to, this.suggest = 0});
  final List<(int, String, int)> sources; // id, nhãn, số lấy được tối đa
  final List<(int, String)> targets;
  final int? to;
  final int suggest;

  @override
  State<_TransferSheet> createState() => _TransferSheetState();
}

class _TransferSheetState extends State<_TransferSheet> {
  int? _from;
  late int? _to = widget.to;
  late final _amount = TextEditingController(text: widget.suggest > 0 ? '${widget.suggest}' : '');

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final max = widget.sources.where((s) => s.$1 == _from).firstOrNull?.$3 ?? 0;
    final amount = int.tryParse(_amount.text) ?? 0;
    final ok = _from != null && _to != null && _from != _to && amount > 0 && amount <= max;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Chuyển ngân sách', style: Theme.of(context).textTheme.titleMedium),
        const Text('Tổng ngân sách tháng giữ nguyên.'),
        const SizedBox(height: 8),
        if (widget.sources.isEmpty)
          const Text('Chưa có nhóm nào còn dư để chuyển. Bạn có thể chạm vào một nhóm để nâng hạn mức.')
        else ...[
          DropdownButtonFormField<int>(
            initialValue: _from,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Lấy từ'),
            items: [for (final s in widget.sources) DropdownMenuItem(value: s.$1, child: Text(s.$2))],
            onChanged: (v) => setState(() => _from = v),
          ),
          DropdownButtonFormField<int>(
            initialValue: _to,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Chuyển sang'),
            items: [for (final t in widget.targets) DropdownMenuItem(value: t.$1, child: Text(t.$2))],
            onChanged: (v) => setState(() => _to = v),
          ),
          TextField(
            controller: _amount,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(12)],
            decoration: InputDecoration(
              labelText: 'Số tiền',
              suffixText: 'đ',
              helperText: _from == null ? null : 'Tối đa ${vnd(max)}',
              errorText: _from != null && amount > max ? 'Nhiều hơn số còn lại (${vnd(max)})' : null,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: ok ? () => Navigator.pop(context, (_from!, _to!, amount)) : null,
            child: const Text('Chuyển'),
          ),
        ],
      ]),
    );
  }
}
