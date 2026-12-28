import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/live.dart';
import '../../core/widgets/widgets.dart';
import 'facility_sheet.dart';
import 'home_controller.dart';
import 'home_screen.dart' show ProgressRow;
import 'models.dart';
import 'wording.dart';

class FacilitiesScreen extends ConsumerWidget {
  const FacilitiesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(homeProvider);
    final s = home.value;
    return Scaffold(
      appBar: AppBar(title: const Text('Infrastructure')),
      body: s == null
          ? home.hasError ? MessageView.error(home.error!, onRetry: () => ref.invalidate(homeProvider)) : const LoadingView()
          : ContentWidth(
              child: ListView(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.page, Space.s, Space.page, Space.s),
                  child: _PowerBalance(s),
                ),
                TapRow(
                  onTap: () => _chooseDirective(context, ref, s),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.m),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('Priority: ${directives[s.directive]!.$1}', style: Type.row),
                          Text(directives[s.directive]!.$2, style: Type.small),
                        ]),
                      ),
                      Text('Change', style: Type.smallStrong.copyWith(color: Tone.accent)),
                    ]),
                  ),
                ),
                const Divider(),
                for (final f in s.facilities) ...[_FacilityRow(s, f), const Divider(indent: Space.page)],
                const SizedBox(height: Space.xxl),
              ]),
            ),
    );
  }

  void _chooseDirective(BuildContext context, WidgetRef ref, Snapshot s) => showEpochSheet<void>(
        context,
        (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Production priority', style: Type.title),
          const SizedBox(height: Space.xs),
          Text('Takes effect at once. You can change it whenever you like.', style: Type.small),
          const SizedBox(height: Space.s),
          for (final e in directives.entries)
            Semantics(
              button: true,
              selected: e.key == s.directive,
              child: InkWell(
                onTap: () async {
                  HapticFeedback.selectionClick();
                  final ok = await attempt(c, () => ref.read(homeProvider.notifier).setDirective(e.key));
                  if (ok && c.mounted) Navigator.pop(c);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.m),
                  child: Row(children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(e.value.$1, style: Type.row), Text(e.value.$2, style: Type.small)])),
                    if (e.key == s.directive) const Icon(Icons.check_rounded, color: Tone.accent),
                  ]),
                ),
              ),
            ),
        ]),
      );
}

class _PowerBalance extends StatelessWidget {
  const _PowerBalance(this.s);
  final Snapshot s;
  @override
  Widget build(BuildContext context) {
    final short = s.powerDemand > s.powerSupply;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Power in use', style: Type.small),
      Text.rich(TextSpan(children: [
        TextSpan(text: plain(s.powerDemand), style: Type.display.copyWith(color: short ? Tone.attention : Tone.text)),
        TextSpan(text: '  of ${plain(s.powerSupply)} MW', style: Type.row.copyWith(color: Tone.textSoft)),
      ])),
      const SizedBox(height: Space.m),
      Meter(s.powerSupply == 0 ? (short ? 1 : 0) : s.powerDemand / s.powerSupply, color: short ? Tone.attention : Tone.accent),
    ]);
  }
}

class _FacilityRow extends StatelessWidget {
  const _FacilityRow(this.s, this.f);
  final Snapshot s;
  final Facility f;

  @override
  Widget build(BuildContext context) {
    final order = s.orderFor(f.key);
    if (order != null) {
      return ProgressRow(title: '${f.name}, level ${order.level}', startedAt: order.startedAt, completesAt: order.completesAt, now: () => s.now, onTap: () => showFacility(context, f.key));
    }
    final locked = f.lockedBy != null;
    return TapRow(
      onTap: () => showFacility(context, f.key),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: 14),
        child: Row(children: [
          SizedBox(
            width: 38,
            child: Text(f.level == 0 ? '\u2013' : '${f.level}', style: Type.title.copyWith(color: locked || f.level == 0 ? Tone.textFaint : f.isOnline ? Tone.text : Tone.attention)),
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(f.name, style: Type.row.copyWith(color: locked ? Tone.textFaint : Tone.text)),
              Text(
                locked ? 'Requires ${f.lockedBy}' : !f.isOnline ? 'Paused' : f.level == 0 ? 'Not built' : outputText(f.outputKind, f.output),
                style: Type.small.copyWith(color: !locked && !f.isOnline ? Tone.attention : null),
              ),
            ]),
          ),
          if (!locked && !f.atEraLimit)
            Live(builder: (_) {
              final can = s.canAfford(f.cost);
              final wait = can ? null : s.timeToAfford(f.cost);
              return Text(can ? (f.level == 0 ? 'Build' : 'Upgrade') : wait == null ? '' : duration(wait),
                  style: Type.smallStrong.copyWith(color: can ? Tone.accent : Tone.textFaint));
            })
          else if (f.atEraLimit && !locked)
            Text('Era limit', style: Type.caption),
        ]),
      ),
    );
  }
}
