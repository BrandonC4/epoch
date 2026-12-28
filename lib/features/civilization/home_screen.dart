import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/illustrations.dart';
import '../../core/widgets/live.dart';
import '../../core/widgets/widgets.dart';
import 'facility_sheet.dart';
import 'home_controller.dart';
import 'models.dart';
import 'wording.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(homeProvider);
    final s = home.value;
    if (s == null) {
      return Scaffold(body: SafeArea(child: home.hasError ? MessageView.error(home.error!, onRetry: () => ref.invalidate(homeProvider)) : const LoadingView()));
    }
    final offline = ref.watch(offlineProvider);
    return Scaffold(
      body: StatusBarShade(
        child: RefreshIndicator.adaptive(
        onRefresh: ref.read(homeProvider.notifier).refresh,
        child: CustomScrollView(slivers: [
          SliverToBoxAdapter(child: ContentWidth(child: _Hero(s, offline: offline))),
          SliverToBoxAdapter(
            child: ContentWidth(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (s.away != null) _Away(s),
                for (final c in s.constraints) _ConstraintRow(c, s),
                if (s.nextEra?.isReady ?? false) _EraReady(s),
                _InProgress(s),
                const _Rule(),
                for (final k in const ['minerals', 'biomass', 'alloys', 'research'])
                  if (k != 'alloys' || s.stocks[k]!.amount > 0 || (s.maybeFacility('manufactory')?.level ?? 0) > 0) StockRow(s, k),
                _Personal(s),
                const _Rule(),
                _Settlement(s),
                if (s.nextEra != null && !s.nextEra!.isReady) ...[const _Rule(), _NextEra(s)],
                const _Rule(),
                SectionHeader('Recent', action: 'History', onAction: () => context.push('/history/civilization/${s.card.id}')),
                for (final d in s.developments) _Development(d, s.now),
                const SizedBox(height: Space.xl),
              ]),
            ),
          ),
        ]),
      ),
      ),
    );
  }
}

/// Separates groups without boxing them.
class _Rule extends StatelessWidget {
  const _Rule();
  @override
  Widget build(BuildContext context) => const Padding(padding: EdgeInsets.symmetric(vertical: Space.s), child: Divider());
}

class _Hero extends StatelessWidget {
  const _Hero(this.s, {required this.offline});
  final Snapshot s;
  final bool offline;

  @override
  Widget build(BuildContext context) {
    final credits = s.stocks['credits']!;
    return ClipRect(
      child: Stack(children: [
        Positioned(
          right: Space.page,
          top: 54 + MediaQuery.paddingOf(context).top,
          child: PlanetArt(seed: s.planet.seed, classification: s.planet.classification, water: s.planet.water, size: 92, label: '${s.planet.designation}, your planet'),
        ),
        SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.page, Space.s, Space.page, Space.m),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: TapRow(
                    onTap: () => context.push('/civilization/${s.card.id}'),
                    child: Row(children: [
                      Emblem(s.card.emblem, size: 32),
                      const SizedBox(width: Space.m),
                      Flexible(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(s.card.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Type.heading),
                          Text(s.card.era, style: Type.caption.copyWith(color: Tone.textSoft)),
                        ]),
                      ),
                    ]),
                  ),
                ),
                const SizedBox(width: Space.m),
                _Bell(s.unread),
              ]),
              const SizedBox(height: Space.l),
              Text('Treasury', style: Type.small),
              Live(
                builder: (_) => FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(amount(s.live(credits)), style: Type.figure, semanticsLabel: '${amount(s.live(credits))} credits'),
                ),
              ),
              const SizedBox(height: 2),
              Text('${rate(credits.rate)} credits an hour', style: Type.smallStrong.copyWith(color: credits.rate < 0 ? Tone.loss : Tone.accent)),
              if (offline)
                Padding(
                  padding: const EdgeInsets.only(top: Space.s),
                  child: Text('Offline. Figures are estimates from ${ago(s.asOf, s.now)} ago.', style: Type.small.copyWith(color: Tone.attention)),
                ),
              const SizedBox(height: Space.l),
              Row(children: [
                Expanded(child: EpochButton('Build', onPressed: () => context.go('/home/infrastructure'))),
                const SizedBox(width: Space.s),
                Expanded(child: EpochButton('Research', tone: ButtonTone.quiet, onPressed: () => context.go('/home/research'))),
              ]),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _Bell extends StatelessWidget {
  const _Bell(this.unread);
  final int unread;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: unread == 0 ? 'Notifications' : 'Notifications, $unread unread',
        excludeSemantics: true,
        child: InkResponse(
          onTap: () => context.push('/notifications'),
          radius: 24,
          child: SizedBox(
            width: 44,
            height: 44,
            
            child: Stack(alignment: Alignment.center, children: [
              const Icon(Icons.notifications_none_rounded, size: 23),
              if (unread > 0)
                Positioned(top: 10, right: 11, child: Container(width: 8, height: 8, decoration: const BoxDecoration(color: Tone.attention, shape: BoxShape.circle))),
            ]),
          ),
        ),
      );
}

class _Away extends ConsumerWidget {
  const _Away(this.s);
  final Snapshot s;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = s.away!;
    final gains = [
      for (final k in const ['credits', 'minerals', 'biomass', 'alloys', 'research', 'population'])
        if ((a.changes[k] ?? 0).abs() >= 1) (k, a.changes[k]!),
    ];
    final done = [
      for (final f in a.facilities) '${facilityName(f.facility)} level ${f.level}',
      for (final t in a.technologies) technologyName(t),
    ];
    return Container(
      decoration: const BoxDecoration(border: Border.symmetric(horizontal: BorderSide(color: Tone.line, width: 0.5))),
      margin: const EdgeInsets.only(bottom: Space.s),
      padding: const EdgeInsets.fromLTRB(Space.page, Space.m, Space.page, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('While you were away', style: Type.heading),
        Text(duration(Duration(minutes: s.asOf.difference(a.since).inMinutes)), style: Type.small),
        const SizedBox(height: Space.s),
        for (final (k, v) in gains) KeyValueRow(resourceNames[k]!, rate(v), valueColor: v > 0 ? Tone.accent : Tone.loss),
        if (done.isNotEmpty) KeyValueRow('Completed', done.join('\n')),
        if (gains.isEmpty && done.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: Space.s), child: Text('Nothing changed. Everything is as you left it.', style: Type.small)),
        TextAction('Dismiss', onTap: () => attempt(context, ref.read(homeProvider.notifier).dismissAway)),
      ]),
    );
  }
}

class _ConstraintRow extends StatelessWidget {
  const _ConstraintRow(this.c, this.s);
  final Constraint c;
  final Snapshot s;

  @override
  Widget build(BuildContext context) {
    final e = explain(c, s);
    return TapRow(
      onTap: () => c.kind == 'research_storage' ? context.go('/home/research') : showFacility(context, c.facility),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.page, Space.l, Space.page, Space.xs),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(width: 3, height: 40, margin: const EdgeInsets.only(top: 3), color: Tone.attention),
          const SizedBox(width: Space.m),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(e.title, style: Type.row.copyWith(color: Tone.attention)),
              Text(e.body, style: Type.small),
            ]),
          ),
          const Icon(Icons.chevron_right_rounded, color: Tone.textFaint),
        ]),
      ),
    );
  }
}

class _EraReady extends ConsumerWidget {
  const _EraReady(this.s);
  final Snapshot s;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = s.nextEra!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.page, Space.xl, Space.page, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Ready for the ${n.name}', style: Type.title),
        const SizedBox(height: Space.xs),
        Text('${n.summary} This is recorded permanently and announced on Signal.', style: Type.body.copyWith(color: Tone.textSoft)),
        const SizedBox(height: Space.l),
        EpochButton('Enter the ${n.name}', onPressed: () async {
          if (await attempt(context, ref.read(homeProvider.notifier).advanceEra)) HapticFeedback.heavyImpact();
        }),
      ]),
    );
  }
}

class _InProgress extends StatelessWidget {
  const _InProgress(this.s);
  final Snapshot s;

  @override
  Widget build(BuildContext context) {
    final r = s.activeResearch;
    final free = s.slots - s.orders.length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final o in s.orders)
        ProgressRow(
          title: '${facilityName(o.facility)}, level ${o.level}',
          startedAt: o.startedAt,
          completesAt: o.completesAt,
          now: () => s.now,
          onTap: () => showFacility(context, o.facility),
        ),
      if (r != null) ProgressRow(title: r.name, startedAt: r.startedAt!, completesAt: r.completesAt!, now: () => s.now, onTap: () => context.go('/home/research')),
      if (free > 0) _Idle(free == 1 ? 'A construction crew is free' : '$free construction crews are free', _suggestion(s), () => context.go('/home/infrastructure')),
      if (r == null)
        s.facility('laboratory').level == 0
            ? _Idle('No research yet', 'Build a research laboratory to begin.', () => showFacility(context, 'laboratory'))
            : _Idle('Laboratories are free', 'Choose the next project.', () => context.go('/home/research')),
    ]);
  }

  /// Points at the next useful thing without deciding for the player.
  static String _suggestion(Snapshot s) {
    for (final k in const ['solar_array', 'extractor', 'farm', 'habitation', 'laboratory', 'storage']) {
      if (s.facility(k).level == 0 && s.orderFor(k) == null) return 'You have no ${facilityName(k).toLowerCase()} yet.';
    }
    final need = s.nextEra?.requirements.where((r) => r.kind == 'facility' && !r.met).firstOrNull;
    if (need != null) return '${facilityName(need.key)} level ${need.target} is needed for the ${s.nextEra!.name}.';
    return 'Choose what to expand.';
  }
}

class _Idle extends StatelessWidget {
  const _Idle(this.title, this.body, this.onTap);
  final String title, body;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => TapRow(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.m),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: Type.row), Text(body, style: Type.small)])),
            const Icon(Icons.chevron_right_rounded, color: Tone.textFaint),
          ]),
        ),
      );
}

class ProgressRow extends StatelessWidget {
  const ProgressRow({super.key, required this.title, required this.startedAt, required this.completesAt, required this.now, this.onTap});
  final String title;
  final DateTime startedAt, completesAt;
  final DateTime Function() now;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => TapRow(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.m),
          child: Live(builder: (_) {
            final left = completesAt.difference(now());
            final total = completesAt.difference(startedAt).inMilliseconds;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text(title, style: Type.row)),
                Text(left.isNegative ? 'Finishing' : duration(left), style: Type.smallStrong.copyWith(color: Tone.textSoft)),
              ]),
              const SizedBox(height: Space.s),
              Meter(1 - left.inMilliseconds / total),
            ]);
          }),
        ),
      );
}

class StockRow extends StatelessWidget {
  const StockRow(this.s, this.resource, {super.key});
  final Snapshot s;
  final String resource;

  @override
  Widget build(BuildContext context) {
    final k = s.stocks[resource]!;
    return TapRow(
      onTap: () => _detail(context, k),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.m),
        child: Live(builder: (_) {
          final v = s.live(k);
          final full = k.cap != null && v >= k.cap!;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
              Expanded(child: Text(resourceNames[resource]!, style: Type.row)),
              Text(amount(v), style: Type.row),
              SizedBox(
                width: 92,
                child: Text(full && k.produced > 0 ? 'Full' : '${rate(k.rate)}/h',
                    textAlign: TextAlign.right, style: Type.small.copyWith(color: full && k.produced > 0 ? Tone.attention : k.rate < 0 ? Tone.loss : k.rate > 0 ? Tone.accent : Tone.textFaint)),
              ),
            ]),
            const SizedBox(height: Space.s),
            Meter(k.cap == null ? 0 : v / k.cap!, height: 2, color: full ? Tone.attention : Tone.textFaint),
          ]);
        }),
      ),
    );
  }

  void _detail(BuildContext context, Stock k) => showEpochSheet<void>(
        context,
        (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(resourceNames[resource]!, style: Type.title),
          const SizedBox(height: Space.m),
          KeyValueRow('In reserve', amount(s.live(k))),
          KeyValueRow('Storage limit', amount(k.cap!)),
          const Divider(),
          KeyValueRow('Produced', '${plain(k.produced.round())} an hour'),
          KeyValueRow('Consumed', '${plain(k.consumed.round())} an hour', detail: switch (resource) { 'biomass' => 'by ${plain(s.population)} residents', 'minerals' when k.consumed > 0 => 'by manufactories', _ => null }),
          KeyValueRow('Net', '${rate(k.rate)} an hour', valueColor: k.rate < 0 ? Tone.loss : Tone.accent),
          if (k.rate > 0 && k.cap != null && k.amount < k.cap!)
            KeyValueRow('Full in', duration(Duration(minutes: ((k.cap! - s.live(k)) / k.rate * 60).round()))),
          const SizedBox(height: Space.m),
          EpochButton(switch (resource) { 'research' => 'Open research', _ => 'Open infrastructure' }, tone: ButtonTone.quiet, onPressed: () {
            Navigator.pop(c);
            context.go(resource == 'research' ? '/home/research' : '/home/infrastructure');
          }),
        ]),
      );
}

class _Settlement extends StatelessWidget {
  const _Settlement(this.s);
  final Snapshot s;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: Column(children: [
          KeyValueRow('Simulated population', plain(s.population),
              detail: s.populationTarget > s.population ? 'growing towards ${plain(s.populationTarget)}' : s.populationTarget < s.population ? 'shrinking' : 'housing for ${plain(s.housing)}'),
          KeyValueRow('Workforce', '${plain(s.workers)} for ${plain(s.jobs)} jobs', valueColor: s.workers < s.jobs ? Tone.attention : null),
          KeyValueRow('Power', '${plain(s.powerDemand)} of ${plain(s.powerSupply)} MW', valueColor: s.powerDemand > s.powerSupply ? Tone.attention : null),
          KeyValueRow('Operating efficiency', percent(s.efficiency), valueColor: s.efficiency < 1 ? Tone.attention : Tone.accent),
        ]),
      );
}

class _NextEra extends StatelessWidget {
  const _NextEra(this.s);
  final Snapshot s;
  @override
  Widget build(BuildContext context) {
    final n = s.nextEra!;
    if (n.isReady) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader(n.name),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(n.isOpen ? n.summary : '${n.summary} This era has not opened yet.', style: Type.small),
          const SizedBox(height: Space.s),
          for (final r in n.requirements)
            KeyValueRow(requirementText(r, s), r.met ? 'Met' : r.kind == 'technology' ? 'Not yet' : '${plain(r.current)} of ${plain(r.target)}', valueColor: r.met ? Tone.accent : null),
        ]),
      ),
    ]);
  }
}

class _Personal extends StatelessWidget {
  const _Personal(this.s);
  final Snapshot s;
  @override
  Widget build(BuildContext context) => TapRow(
        onTap: () => context.go('/exchange'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.s),
          child: Live(
            builder: (_) => Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Personal credits', style: Type.row),
                  Text('${rate(s.personal.rate)} an hour, your founder\u2019s stipend', style: Type.small),
                ]),
              ),
              Text(amount(s.live(s.personal)), style: Type.row),
              const SizedBox(width: Space.xs),
              const Icon(Icons.chevron_right_rounded, color: Tone.textFaint),
            ]),
          ),
        ),
      );
}

class _Development extends StatelessWidget {
  const _Development(this.d, this.now);
  final HistoryEvent d;
  final DateTime now;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.s),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(eventText(d.kind, d.payload), style: Type.small.copyWith(color: Tone.text))),
          const SizedBox(width: Space.l),
          Text(ago(d.occurredAt, now), style: Type.caption),
        ]),
      );
}
