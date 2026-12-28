import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/alerts.dart';
import '../../core/format.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/live.dart';
import '../../core/widgets/widgets.dart';
import 'home_controller.dart';
import 'home_screen.dart' show ProgressRow;
import 'models.dart';
import 'wording.dart';

void showFacility(BuildContext context, String key) => showEpochSheet<void>(context, (_) => FacilitySheet(facilityKey: key));

/// Cost lines, each marked if it cannot be met yet.
class CostTable extends StatelessWidget {
  const CostTable({super.key, required this.s, required this.cost});
  final Snapshot s;
  final Map<String, double> cost;
  @override
  Widget build(BuildContext context) => Live(
        builder: (_) => Column(children: [
          for (final e in cost.entries)
            () {
              final held = s.held(e.key);
              final short = held < e.value;
              return KeyValueRow(resourceNames[e.key]!, amount(e.value), valueColor: short ? Tone.attention : null, detail: short ? 'you have ${amount(held)}' : null);
            }(),
        ]),
      );
}

/// Offered once, at the moment it is useful: after work that will finish while the player is away.
Future<void> offerAlerts(BuildContext context, WidgetRef ref, Duration work) async {
  if (work < const Duration(minutes: 10)) return;
  final alerts = ref.read(alertsProvider);
  if (_offered || await alerts.isAllowed() || !context.mounted) return;
  _offered = true;
  final yes = await confirm(context,
      title: 'Know when it is done?', body: 'This finishes in ${duration(work)}. epoch can send one alert when it does. You can change this in Settings.', action: 'Send an alert');
  if (yes && await alerts.request()) await ref.read(homeProvider.notifier).refresh();
}

bool _offered = false;

class FacilitySheet extends ConsumerWidget {
  const FacilitySheet({super.key, required this.facilityKey});
  final String facilityKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(homeProvider).value;
    final f = s?.maybeFacility(facilityKey);
    if (s == null || f == null) return const SizedBox(height: 120, child: LoadingView());
    final order = s.orderFor(f.key);
    final next = f.level + 1;
    String change(String now, String then) => f.level == 0 ? then : '$now \u2192 $then';

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text(f.name, style: Type.title)),
        Text(f.level == 0 ? 'Not built' : 'Level ${f.level}', style: Type.smallStrong.copyWith(color: Tone.textSoft)),
      ]),
      const SizedBox(height: Space.xs),
      Text(f.summary, style: Type.small),
      const SizedBox(height: Space.l),
      if (f.lockedBy != null)
        Text('Requires ${f.lockedBy}.', style: Type.body.copyWith(color: Tone.attention))
      else ...[
        if (!f.atEraLimit) Text(f.level == 0 ? 'What it provides' : 'Upgrade to level $next', style: Type.heading),
        const SizedBox(height: Space.xs),
        KeyValueRow('Output', f.atEraLimit ? outputText(f.outputKind, f.output) : change(_short(f, f.output), outputText(f.outputKind, f.nextOutput))),
        if (f.inputMinerals > 0) KeyValueRow('Consumes', '${plain((f.atEraLimit ? f.output : f.nextOutput) * f.inputMinerals ~/ 1)} minerals/h'),
        if (f.nextPower > 0) KeyValueRow('Power', f.atEraLimit ? '${plain(f.power)} MW' : change(plain(f.power), '${plain(f.nextPower)} MW')),
        if (f.nextJobs > 0) KeyValueRow('Staff', f.atEraLimit ? plain(f.jobs) : change(plain(f.jobs), plain(f.nextJobs))),
        KeyValueRow('Upkeep', f.atEraLimit ? '${plain(f.upkeep)} credits/h' : change(plain(f.upkeep), '${plain(f.nextUpkeep)} credits/h')),
        const Padding(padding: EdgeInsets.symmetric(vertical: Space.s), child: Divider()),
        if (order != null)
          Transform.translate(
            offset: const Offset(0, 0),
            child: ProgressRow(title: 'Building level ${order.level}', startedAt: order.startedAt, completesAt: order.completesAt, now: () => s.now),
          )
        else if (f.atEraLimit)
          Text('This is the highest level in the ${s.card.era}. The next era raises the limit.', style: Type.small)
        else ...[
          CostTable(s: s, cost: f.cost),
          KeyValueRow('Time', duration(f.time)),
          const SizedBox(height: Space.m),
          Live(builder: (_) {
            final busy = s.orders.length >= s.slots;
            final wait = s.timeToAfford(f.cost);
            final affordable = s.canAfford(f.cost);
            return EpochButton(
              f.level == 0 ? 'Build' : 'Upgrade to level $next',
              detail: busy
                  ? 'All construction crews are occupied'
                  : affordable
                      ? null
                      : wait == null
                          ? _why(f, s)
                          : 'Affordable in ${duration(wait)}',
              onPressed: busy || !affordable
                  ? null
                  : () async {
                      final done = await attempt(context, () => ref.read(homeProvider.notifier).build_(f.key));
                      if (done && context.mounted) {
                        await offerAlerts(context, ref, f.time);
                        if (context.mounted) Navigator.of(context).pop();
                      }
                    },
            );
          }),
        ],
        if (f.canIdle && f.level > 0) ...[
          const SizedBox(height: Space.s),
          EpochButton(f.isOnline ? 'Pause this facility' : 'Resume this facility',
              tone: ButtonTone.quiet,
              detail: f.isOnline ? 'Frees its power, staff and upkeep' : null,
              onPressed: () => attempt(context, () => ref.read(homeProvider.notifier).setOnline(f.key, !f.isOnline))),
        ],
      ],
    ]);
  }

  static String _short(Facility f, double v) => switch (f.outputKind) { 'storage' => plain(v.round()), 'housing' => plain(v.floor()), 'power' => plain(v), _ => plain(v.round()) };

  static String _why(Facility f, Snapshot s) {
    for (final e in f.cost.entries) {
      final k = s.stocks[e.key]!;
      if (k.cap != null && e.value > k.cap!) return 'Needs more ${e.key} than you can store. Expand storage first';
      if (s.held(e.key) < e.value && k.rate <= 0) return 'You are not gaining ${e.key}';
    }
    return 'Not affordable yet';
  }
}
