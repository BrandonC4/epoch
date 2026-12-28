import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/live.dart';
import '../../core/widgets/widgets.dart';
import '../auth/session.dart';
import '../civilization/home_controller.dart';
import '../civilization/wording.dart';

class LedgerEntry {
  LedgerEntry.fromJson(Json j)
      : id = j['id'] as int,
        resource = j['resource'] as String,
        delta = parseNum(j['amount']),
        balance = parseNum(j['balance']),
        kind = j['kind'] as String,
        reference = j['reference'] as String?,
        createdAt = parseTime(j['created_at']);
  final int id;
  final String resource, kind;
  final double delta, balance;
  final String? reference;
  final DateTime createdAt;

  String get title {
    final parts = (reference ?? '').split(':');
    return switch (kind) {
      'grant' => reference == 'founding' ? 'Founding grant' : 'Registration grant',
      'production' => 'Net production',
      'construction' => '${facilityName(parts.first)} level ${parts.last}',
      'research' => technologyName(reference!),
      'stipend' => 'Founder\u2019s stipend',
      'contribution' => delta < 0 ? 'Contribution to the treasury' : 'Contribution received',
      'milestone' => '${eraNames[reference] ?? 'Milestone'} award',
      _ => kind,
    };
  }
}

class LedgerController extends AsyncNotifier<({List<LedgerEntry> items, bool more})> {
  LedgerController(this.owner);
  final String owner;
  static const _size = 40;
  bool _loading = false;

  Future<List<LedgerEntry>> _page(int? before) async =>
      [for (final e in parseList(await ref.read(apiProvider).call<List<dynamic>>('get_ledger', {'p_owner_kind': owner, 'p_before': before, 'p_limit': _size}))) LedgerEntry.fromJson(e)];

  @override
  Future<({List<LedgerEntry> items, bool more})> build() async {
    ref.watch(sessionProvider.select((s) => s.value?.profile?.id));
    final p = await _page(null);
    return (items: p, more: p.length == _size);
  }

  Future<void> more() async {
    final now = state.value;
    if (_loading || now == null || !now.more) return;
    _loading = true;
    try {
      final p = await _page(now.items.last.id);
      if (ref.mounted) state = AsyncData((items: [...now.items, ...p], more: p.length == _size));
    } on AppError {
      // Scrolling again retries.
    } finally {
      _loading = false;
    }
  }
}

final ledgerProvider = AsyncNotifierProvider.autoDispose.family<LedgerController, ({List<LedgerEntry> items, bool more}), String>(LedgerController.new);

class ExchangeScreen extends ConsumerStatefulWidget {
  const ExchangeScreen({super.key});
  @override
  ConsumerState<ExchangeScreen> createState() => _ExchangeScreenState();
}

class _ExchangeScreenState extends ConsumerState<ExchangeScreen> {
  String _owner = 'person';

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(homeProvider).value;
    final ledger = ref.watch(ledgerProvider(_owner));
    final v = ledger.value;
    final stock = s == null ? null : _owner == 'person' ? s.personal : s.stocks['credits']!;
    return Scaffold(
      appBar: AppBar(titleSpacing: Space.page, title: Text('Exchange', style: Type.title)),
      body: Column(children: [
        Segments(options: const {'person': 'Personal', 'civilization': 'Treasury'}, value: _owner, onChanged: (x) => setState(() => _owner = x)),
        Expanded(
          child: RefreshIndicator.adaptive(
            onRefresh: () => ref.refresh(ledgerProvider(_owner).future).then((_) {}, onError: (_) {}),
            child: NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (n.metrics.extentAfter < 400) ref.read(ledgerProvider(_owner).notifier).more();
                return false;
              },
              child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: [
                SliverToBoxAdapter(
                  child: ContentWidth(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(Space.page, Space.xl, Space.page, 0),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(_owner == 'person' ? 'Personal credits' : '${s?.card.name ?? 'Civilization'} treasury', style: Type.small),
                        if (stock != null) ...[
                          Live(builder: (_) => Text(amount(s!.live(stock)), style: Type.figure)),
                          Text('${rate(stock.rate)} an hour', style: Type.smallStrong.copyWith(color: stock.rate < 0 ? Tone.loss : Tone.accent)),
                        ],
                        const SizedBox(height: Space.l),
                        if (_owner == 'person')
                          EpochButton('Contribute to the treasury', tone: ButtonTone.quiet, onPressed: s == null ? null : () => showEpochSheet<void>(context, (_) => const _Contribute())),
                        const SizedBox(height: Space.l),
                        Text('Trading between civilizations is not open yet. Until then, this is the full record of what you and your civilization own.', style: Type.small),
                      ]),
                    ),
                  ),
                ),
                const SliverToBoxAdapter(child: ContentWidth(child: SectionHeader('Transactions'))),
                if (v == null)
                  SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.all(Space.xl), child: ledger.hasError ? MessageView.error(ledger.error!, onRetry: () => ref.invalidate(ledgerProvider(_owner))) : const LoadingView()))
                else
                  SliverList.builder(itemCount: v.items.length, itemBuilder: (_, i) => ContentWidth(child: _EntryRow(v.items[i]))),
                const SliverToBoxAdapter(child: SizedBox(height: Space.xl)),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow(this.e);
  final LedgerEntry e;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(e.title, style: Type.row.copyWith(fontSize: 15)),
              Text(dateTime(e.createdAt), style: Type.caption),
            ]),
          ),
          const SizedBox(width: Space.l),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('${rate(e.delta)} ${resourceNames[e.resource]!.toLowerCase()}', style: Type.row.copyWith(fontSize: 15, color: e.delta > 0 ? Tone.accent : Tone.text)),
            Text('balance ${amount(e.balance)}', style: Type.caption),
          ]),
        ]),
      );
}

class _Contribute extends ConsumerStatefulWidget {
  const _Contribute();
  @override
  ConsumerState<_Contribute> createState() => _ContributeState();
}

class _ContributeState extends ConsumerState<_Contribute> {
  final _amount = TextEditingController();
  bool _review = false;

  @override
  void initState() {
    super.initState();
    _amount.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(homeProvider).value;
    if (s == null) return const LoadingView();
    final n = int.tryParse(_amount.text) ?? 0;
    final held = s.live(s.personal).floor();
    if (_review) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Review contribution', style: Type.title),
        const SizedBox(height: Space.m),
        KeyValueRow('From', 'Your personal account'),
        KeyValueRow('To', '${s.card.name} treasury'),
        KeyValueRow('Amount', '${plain(n)} credits'),
        KeyValueRow('Left in your account', plain(held - n)),
        const SizedBox(height: Space.s),
        Text('Contributions cannot be withdrawn.', style: Type.small),
        const SizedBox(height: Space.l),
        EpochButton('Contribute ${plain(n)} credits', onPressed: () async {
          final nav = Navigator.of(context);
          if (await attempt(context, () => ref.read(homeProvider.notifier).contribute(n))) {
            HapticFeedback.mediumImpact();
            ref.invalidate(ledgerProvider);
            nav.pop();
          }
        }),
        const SizedBox(height: Space.s),
        EpochButton('Back', tone: ButtonTone.quiet, onPressed: () => setState(() => _review = false)),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Contribute to the treasury', style: Type.title),
      const SizedBox(height: Space.xs),
      Text('Moves credits from your personal account to ${s.card.name}.', style: Type.small),
      const SizedBox(height: Space.l),
      Field(
        label: 'Credits',
        controller: _amount,
        autofocus: true,
        keyboard: TextInputType.number,
        helper: 'You have ${plain(held)}.',
        error: n > held ? 'You have ${plain(held)}.' : null,
        formatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(12)],
      ),
      const SizedBox(height: Space.l),
      EpochButton('Review', onPressed: n < 1 || n > held ? null : () => setState(() => _review = true)),
    ]);
  }
}
