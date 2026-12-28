import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/illustrations.dart';
import '../../core/widgets/live.dart';
import '../../core/widgets/widgets.dart';
import '../auth/auth_screens.dart';
import '../auth/session.dart';
import '../civilization/home_controller.dart';
import '../civilization/models.dart';
import '../civilization/planet_details.dart';
import '../signal/signal_controller.dart';

Future<void> _signOut(WidgetRef ref) => ref.read(supabaseProvider).auth.signOut();

class IdentityStep extends ConsumerStatefulWidget {
  const IdentityStep({super.key});
  @override
  ConsumerState<IdentityStep> createState() => _IdentityStepState();
}

class _IdentityStepState extends ConsumerState<IdentityStep> {
  final _name = TextEditingController(), _username = TextEditingController();
  Timer? _debounce;
  String? _nameError, _usernameError, _usernameNote;

  @override
  void dispose() {
    _debounce?.cancel();
    _name.dispose();
    _username.dispose();
    super.dispose();
  }

  void _check(String v) {
    _debounce?.cancel();
    setState(() => _usernameError = _usernameNote = null);
    if (!RegExp(r'^[a-z][a-z0-9_]{2,19}$').hasMatch(v)) return;
    _debounce = Timer(const Duration(milliseconds: 400), () async {
      try {
        final free = await ref.read(apiProvider).call<bool>('username_available', {'p_username': v});
        if (!mounted || _username.text != v) return;
        setState(() => free ? _usernameNote = '@$v is available' : _usernameError = '@$v is not available');
      } on AppError {
        // Registration checks again, so a failed lookup is not worth interrupting for.
      }
    });
  }

  Future<void> _submit() async {
    final name = _name.text.trim(), username = _username.text;
    setState(() {
      _nameError = name.isEmpty ? 'Enter a name.' : null;
      if (!RegExp(r'^[a-z][a-z0-9_]{2,19}$').hasMatch(username)) {
        _usernameError = '3 to 20 characters: letters, numbers and underscores, starting with a letter.';
      }
    });
    if (_nameError != null || _usernameError != null) return;
    try {
      await ref.read(sessionProvider.notifier).registerIdentity(username, name);
    } on AppError catch (e) {
      if (mounted) setState(() => _usernameError = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => FormPage(
        step: 0.25,
        showBack: false,
        title: 'Who are you?',
        intro: 'This is your personal identity. It stays yours wherever you live and whatever you build.',
        action: EpochButton('Continue', onPressed: _submit),
        footer: TextAction('Use a different account', color: Tone.textSoft, onTap: () => _signOut(ref)),
        children: [
          Field(label: 'Display name', controller: _name, error: _nameError, onChanged: (_) => _nameError == null ? null : setState(() => _nameError = null), autofocus: true, maxLength: 40, capitalization: TextCapitalization.words, action: TextInputAction.next),
          const SizedBox(height: Space.s),
          Field(
            label: 'Username',
            controller: _username,
            prefix: '@',
            error: _usernameError,
            helper: _usernameNote ?? 'Permanent. Other players find you by this.',
            formatters: [
              TextInputFormatter.withFunction((_, n) => n.copyWith(text: n.text.toLowerCase())),
              FilteringTextInputFormatter.allow(RegExp('[a-z0-9_]')),
              LengthLimitingTextInputFormatter(20),
            ],
            onChanged: _check,
            onSubmitted: (_) => _submit(),
          ),
        ],
      );
}

class PlanetStep extends ConsumerStatefulWidget {
  const PlanetStep({super.key});
  @override
  ConsumerState<PlanetStep> createState() => _PlanetStepState();
}

class _PlanetStepState extends ConsumerState<PlanetStep> with SingleTickerProviderStateMixin {
  late final _reveal = AnimationController(vsync: this, duration: Motion.reveal);
  Planet? _planet;

  @override
  void dispose() {
    _reveal.dispose();
    super.dispose();
  }

  Future<void> _survey() => attempt(context, () async {
        final session = ref.read(sessionProvider.notifier);
        await session.surveyPlanet();
        if (!mounted) return;
        setState(() => _planet = session.surveyedPlanet);
        HapticFeedback.mediumImpact();
        MediaQuery.disableAnimationsOf(context) ? _reveal.value = 1 : unawaited(_reveal.forward());
      });

  @override
  Widget build(BuildContext context) {
    final p = _planet;
    if (p == null) {
      return FormPage(
        step: 0.5,
        showBack: false,
        title: 'Your planet',
        intro: 'An unclaimed world is waiting in an uncharted system. Once surveyed it is yours, and no one else will ever be given the same one.',
        action: EpochButton('Begin survey', onPressed: _survey),
        children: [
          SizedBox(
            height: 260,
            child: Center(child: CustomPaint(size: const Size.square(230), painter: _UnsurveyedPainter())),
          ),
        ],
      );
    }
    final fade = CurvedAnimation(parent: _reveal, curve: const Interval(0.45, 1, curve: Motion.curve));
    return FormPage(
      step: 0.5,
      showBack: false,
      title: p.designation,
      intro: '${p.className} world orbiting ${p.system}, ${'AFMO'.contains(p.starClass[0]) ? 'an' : 'a'} ${p.starClass} star in sector ${p.sector}.',
      action: FadeTransition(opacity: fade, child: EpochButton('Claim this planet', onPressed: () => ref.read(sessionProvider.notifier).acceptPlanet())),
      children: [
        Center(
          child: AnimatedBuilder(
            animation: _reveal,
            builder: (context, child) => ClipOval(
              clipper: _IrisClipper(Motion.curve.transform((_reveal.value / 0.7).clamp(0, 1))),
              child: child,
            ),
            child: PlanetArt(seed: p.seed, classification: p.classification, water: p.water, size: 260, orbit: true),
          ),
        ),
        const SizedBox(height: Space.l),
        FadeTransition(opacity: fade, child: PlanetDetails(p)),
      ],
    );
  }
}

class _IrisClipper extends CustomClipper<Rect> {
  _IrisClipper(this.t);
  final double t;
  @override
  Rect getClip(Size size) => Rect.fromCircle(center: size.center(Offset.zero), radius: size.width * 0.72 * t);
  @override
  bool shouldReclip(_IrisClipper o) => o.t != t;
}

class _UnsurveyedPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final p = Paint()..style = PaintingStyle.stroke..color = Tone.textFaint..strokeWidth = 1;
    for (var i = 0; i < 60; i++) {
      canvas.drawArc(Rect.fromCircle(center: c, radius: size.width * 0.36), i * 0.10472, 0.055, false, p);
    }
    for (var i = 0; i < 4; i++) {
      final d = Offset.fromDirection(i * 1.570796, 1);
      canvas.drawLine(c + d * size.width * 0.42, c + d * size.width * 0.5, p);
    }
    canvas.drawCircle(c, 2, Paint()..color = Tone.accent);
  }

  @override
  bool shouldRepaint(_) => false;
}

class CivilizationStep extends ConsumerStatefulWidget {
  const CivilizationStep({super.key});
  @override
  ConsumerState<CivilizationStep> createState() => _CivilizationStepState();
}

class _CivilizationStepState extends ConsumerState<CivilizationStep> {
  final _name = TextEditingController(), _declaration = TextEditingController();
  var _emblem = const EmblemSpec(0, 0, 0);
  String? _nameError;
  bool _naming = true;

  @override
  void initState() {
    super.initState();
    // A different starting emblem for every planet; the player can change all of it.
    final seed = ref.read(sessionProvider).value?.planet?.seed ?? 1;
    final r = SeededRandom(seed);
    _emblem = EmblemSpec(r.below(EmblemSpec.fields), r.below(EmblemSpec.marks), r.below(EmblemSpec.tones));
  }

  @override
  void dispose() {
    _name.dispose();
    _declaration.dispose();
    super.dispose();
  }

  void _next() {
    final n = _name.text.trim();
    if (n.length < 3) return setState(() => _nameError = 'Use at least 3 characters.');
    FocusScope.of(context).unfocus();
    setState(() {
      _nameError = null;
      _naming = false;
    });
  }

  Future<void> _found() async {
    try {
      await ref.read(sessionProvider.notifier).foundCivilization(_name.text, _declaration.text, _emblem.field, _emblem.mark, _emblem.tone);
      HapticFeedback.mediumImpact();
    } on AppError catch (e) {
      if (!mounted) return;
      final aboutName = e.code == 'NAME_TAKEN';
      setState(() {
        _naming = aboutName || _naming;
        _nameError = aboutName ? e.message : null;
      });
      if (!aboutName) showMessage(context, e.message);
    }
  }

  Widget _options(String label, int n, EmblemSpec Function(int) of, int selected) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: Type.small),
        const SizedBox(height: Space.s),
        Wrap(spacing: Space.s, runSpacing: Space.s, children: [
          for (var i = 0; i < n; i++)
            Semantics(
              button: true,
              selected: i == selected,
              label: '$label ${i + 1}',
              child: GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _emblem = of(i));
                },
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: i == selected ? Tone.text : Colors.transparent, width: 1.5)),
                  child: Emblem(of(i), size: 36),
                ),
              ),
            ),
        ]),
        const SizedBox(height: Space.l),
      ]);

  @override
  Widget build(BuildContext context) {
    if (_naming) {
      return FormPage(
        key: const ValueKey('name'),
        step: 0.75,
        showBack: false,
        title: 'Name your civilization',
        intro: 'It will be entered in the permanent record.',
        action: EpochButton('Continue', onPressed: _next),
        children: [
          Field(label: 'Name', controller: _name, error: _nameError, onChanged: (_) => _nameError == null ? null : setState(() => _nameError = null), autofocus: true, maxLength: 32, capitalization: TextCapitalization.words, onSubmitted: (_) => _next()),
          const SizedBox(height: Space.s),
          Field(label: 'Founding declaration (optional)', controller: _declaration, helper: 'What will it stand for? Everyone can read this.', maxLength: 200, maxLines: null, capitalization: TextCapitalization.sentences),
        ],
      );
    }
    return FormPage(
      key: const ValueKey('emblem'),
      step: 0.9,
      showBack: false,
      title: 'Choose an emblem',
      action: EpochButton('Found ${_name.text.trim()}', onPressed: _found),
      footer: TextAction('Change the name', color: Tone.textSoft, onTap: () => setState(() => _naming = true)),
      children: [
        Center(child: Emblem(_emblem, size: 120)),
        const SizedBox(height: Space.xl),
        _options('Mark', EmblemSpec.marks, (i) => _emblem.copyWith(mark: i), _emblem.mark),
        _options('Field', EmblemSpec.fields, (i) => _emblem.copyWith(field: i), _emblem.field),
        _options('Colour', EmblemSpec.tones, (i) => _emblem.copyWith(tone: i), _emblem.tone),
      ],
    );
  }
}

/// Steps eight to ten: power, first production, then an optional announcement.
class FirstFacilityStep extends ConsumerWidget {
  const FirstFacilityStep({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(homeProvider);
    final s = home.value;
    if (s == null) {
      return Scaffold(body: SafeArea(child: home.hasError ? MessageView.error(home.error!, onRetry: () => ref.invalidate(homeProvider)) : const LoadingView()));
    }
    final solar = s.facility('solar_array'), extractor = s.facility('extractor');
    if (solar.level == 0) {
      return _Build(
        s: s,
        facility: solar,
        step: 0.94,
        title: 'Start with power',
        intro: 'Every facility needs it. Solar arrays run on their own, day and night.',
      );
    }
    if (extractor.level == 0) {
      return _Build(
        s: s,
        facility: extractor,
        step: 0.97,
        title: 'Now something to use it',
        intro: 'Extraction supplies minerals, which nearly everything is built from.',
      );
    }
    return _Announce(s);
  }
}

class _Build extends ConsumerWidget {
  const _Build({required this.s, required this.facility, required this.step, required this.title, required this.intro});
  final Snapshot s;
  final Facility facility;
  final double step;
  final String title, intro;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = s.orderFor(facility.key);
    return FormPage(
      step: step,
      showBack: false,
      title: title,
      intro: intro,
      action: order == null
          ? EpochButton('Build ${facility.name.toLowerCase()}', detail: '${plain(facility.cost['minerals'] ?? 0)} minerals, ${plain(facility.cost['credits'] ?? 0)} credits',
              onPressed: () => attempt(context, () => ref.read(homeProvider.notifier).build_(facility.key)))
          : Live(builder: (_) {
              final left = order.completesAt.difference(s.now);
              final total = order.completesAt.difference(order.startedAt).inMilliseconds;
              return Semantics(
                liveRegion: true,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(left.isNegative ? 'Finishing' : 'Under construction, ${duration(left)} left', style: Type.smallStrong),
                  const SizedBox(height: Space.m),
                  Meter(1 - left.inMilliseconds / total),
                  const SizedBox(height: Space.l),
                ]),
              );
            }),
      children: [
        Center(child: PlanetArt(seed: s.planet.seed, classification: s.planet.classification, water: s.planet.water, size: 220, orbit: true)),
        const SizedBox(height: Space.l),
        KeyValueRow(facility.outputKind == 'power' ? 'Power' : 'Output', facility.outputKind == 'power' ? '${plain(facility.nextOutput)} MW' : '${plain(facility.nextOutput.round())} minerals/h'),
        if (facility.nextPower > 0) KeyValueRow('Uses', '${plain(facility.nextPower)} MW'),
        KeyValueRow('Time', duration(facility.time)),
      ],
    );
  }
}

class _Announce extends ConsumerStatefulWidget {
  const _Announce(this.s);
  final Snapshot s;
  @override
  ConsumerState<_Announce> createState() => _AnnounceState();
}

class _AnnounceState extends ConsumerState<_Announce> {
  late final _text = TextEditingController(
      text: '${widget.s.card.name} has been founded on ${widget.s.planet.designation}.${widget.s.declaration.isEmpty ? '' : ' ${widget.s.declaration}'}');
  final _key = newRequestKey();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _publish() async {
    final ok = await attempt(context, () => ref.read(signalActionsProvider).publish(_text.text, key: _key, attachmentKind: 'civilization', attachmentRef: widget.s.card.id));
    if (ok && mounted) context.go('/home');
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(homeProvider).value ?? widget.s;
    return FormPage(
      step: 1,
      showBack: false,
      title: '${s.card.name} is producing',
      intro: 'This continues while you are away, until storage is full.',
      action: EpochButton('Publish on Signal', onPressed: _publish),
      footer: TextAction('Skip the announcement', color: Tone.textSoft, onTap: () => context.go('/home')),
      children: [
        Live(builder: (_) => Text(plain(s.held('minerals').floor()), style: Type.figure)),
        Text('minerals, ${rate(s.stocks['minerals']!.rate)} an hour', style: Type.small.copyWith(color: Tone.accent)),
        const SizedBox(height: Space.xxl),
        Text('Announce your founding', style: Type.heading),
        const SizedBox(height: Space.xs),
        Text('Signal is where civilizations speak to each other. This is optional.', style: Type.small),
        const SizedBox(height: Space.m),
        Field(label: 'Announcement', controller: _text, maxLines: null, maxLength: 500, capitalization: TextCapitalization.sentences),
      ],
    );
  }
}
