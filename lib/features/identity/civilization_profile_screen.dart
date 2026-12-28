import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/illustrations.dart';
import '../../core/widgets/widgets.dart';
import '../civilization/models.dart';
import '../civilization/planet_details.dart';
import '../signal/post_tile.dart';
import '../signal/search_screen.dart' show FollowButton, PersonTile;
import '../signal/signal_screen.dart' show PostList;
import 'cover.dart';
import 'history_screen.dart';

class CivilizationProfile {
  CivilizationProfile.fromJson(Json j)
      : card = CivilizationCard.fromJson(j),
        declaration = j['declaration'] as String,
        planet = Planet.fromJson(j['planet'] as Json),
        founder = j['founder'] == null ? null : Person.fromJson(j['founder'] as Json),
        mine = j['mine'] as bool,
        following = j['following'] as bool,
        asOf = parseTime(j['as_of']),
        technologies = j['technologies'] as int,
        firsts = j['firsts'] as int,
        followers = j['followers'] as int;
  final CivilizationCard card;
  final String declaration;
  final Planet planet;
  final Person? founder;
  final bool mine, following;
  final DateTime asOf;
  final int technologies, firsts, followers;
}

final civilizationProvider = FutureProvider.autoDispose.family<CivilizationProfile, String>((ref, id) async {
  final j = await ref.watch(apiProvider).call<Json>('get_civilization', {'p_civilization': id});
  return CivilizationProfile.fromJson(j);
});

enum _Tab { posts, overview, planet, history }

class CivilizationProfileScreen extends ConsumerStatefulWidget {
  const CivilizationProfileScreen({super.key, required this.id});
  final String id;
  @override
  ConsumerState<CivilizationProfileScreen> createState() => _CivilizationProfileScreenState();
}

class _CivilizationProfileScreenState extends ConsumerState<CivilizationProfileScreen> {
  var _tab = _Tab.posts;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(civilizationProvider(widget.id));
    final c = async.value;
    if (c == null) {
      return Scaffold(appBar: AppBar(), body: async.hasError ? MessageView.error(async.error!, onRetry: () => ref.invalidate(civilizationProvider(widget.id))) : const LoadingView());
    }
    return Scaffold(
      appBar: AppBar(titleSpacing: 0, title: Text(c.card.name, style: Type.heading), actions: [
        if (!c.mine)
          IconButton(tooltip: 'Report', icon: const Icon(Icons.outlined_flag_rounded), onPressed: () => showReport(context, ref, 'civilization', c.card.id)),
      ]),
      body: CustomScrollView(slivers: [
        SliverToBoxAdapter(
          child: ContentWidth(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ProfileTop(
                cover: PlanetCover(seed: c.planet.seed, classification: c.planet.classification, water: c.planet.water),
                portrait: Emblem(c.card.emblem, size: 76),
                actions: [
                  if (c.mine)
                    PillButton('Manage', filled: false, onTap: () => context.go('/home'))
                  else
                    FollowButton(kind: 'civilization', id: c.card.id, following: c.following, onChanged: () => ref.invalidate(civilizationProvider(widget.id))),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.page, Space.s, Space.page, Space.s),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(c.card.name, style: Type.title),
                  Text('${c.card.dormant ? 'Dormant' : c.card.era} on ${c.planet.designation}', style: Type.small.copyWith(color: c.card.dormant ? Tone.attention : Tone.textFaint)),
                  if (c.declaration.isNotEmpty) ...[const SizedBox(height: Space.s), Text(c.declaration, style: Type.body)],
                  const SizedBox(height: Space.s),
                  Tally([(plain(c.followers), c.followers == 1 ? 'follower' : 'followers'), (plain(c.card.population), 'simulated residents')]),
                ]),
              ),
            ]),
          ),
        ),
        SliverPersistentHeader(
          pinned: true,
          delegate: PinnedTabs(ContentWidth(
            child: Segments(options: const {_Tab.posts: 'Posts', _Tab.overview: 'About', _Tab.planet: 'Planet', _Tab.history: 'History'}, value: _tab, onChanged: (v) => setState(() => _tab = v)),
          )),
        ),
        SliverToBoxAdapter(
          child: ContentWidth(
            child: switch (_tab) {
              _Tab.posts => PostList((author: null, civilization: c.card.id, tag: null), where: (post, _) => post.parentId == null, empty: 'No posts yet.'),
              _Tab.overview => _Overview(c),
              _Tab.planet => Padding(
                  padding: const EdgeInsets.fromLTRB(Space.page, Space.l, Space.page, Space.xxl),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(c.planet.designation, style: Type.title),
                    Text('${c.planet.className} world, ${c.planet.system} system, sector ${c.planet.sector}', style: Type.small),
                    const SizedBox(height: Space.m),
                    PlanetDetails(c.planet),
                  ]),
                ),
              _Tab.history => Padding(
                  padding: const EdgeInsets.only(top: Space.l),
                  child: switch (ref.watch(historyProvider((kind: 'civilization', id: c.card.id)))) {
                    AsyncValue(:final value?) => Timeline(value),
                    AsyncValue(:final error?) => MessageView.error(error, onRetry: () => ref.invalidate(historyProvider)),
                    _ => const Padding(padding: EdgeInsets.all(Space.xxl), child: LoadingView()),
                  },
                ),
            },
          ),
        ),
      ]),
    );
  }
}

class _Overview extends StatelessWidget {
  const _Overview(this.c);
  final CivilizationProfile c;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.page, Space.l, Space.page, 0),
          child: Column(children: [
            KeyValueRow('Founded', date(c.card.foundedAt)),
            KeyValueRow('Registered players', c.founder == null ? '0' : '1'),
            KeyValueRow('Simulated population', plain(c.card.population), detail: 'recorded ${ago(c.asOf, DateTime.now().toUtc())}${ago(c.asOf, DateTime.now().toUtc()).contains(RegExp(r'^\d+[mhd]$')) ? ' ago' : ''}'),
            KeyValueRow('Technologies', plain(c.technologies)),
            if (c.firsts > 0) KeyValueRow('Universe firsts', plain(c.firsts), valueColor: Tone.accent),
          ]),
        ),
        const SectionHeader('Founder'),
        if (c.founder != null)
          PersonTile(c.founder!)
        else
          Padding(padding: const EdgeInsets.symmetric(horizontal: Space.page), child: Text('The founder is no longer registered. The civilization remains on record.', style: Type.small)),
        const SizedBox(height: Space.xxl),
      ]);
}
