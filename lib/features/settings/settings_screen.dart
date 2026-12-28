import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SignOutScope;

import '../../core/alerts.dart';
import '../../core/api.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/widgets.dart';
import '../auth/auth_screens.dart' show FormPage;
import '../auth/session.dart';
import '../civilization/home_controller.dart';
import '../civilization/models.dart';
import '../identity/profile_screen.dart';
import '../signal/post_tile.dart' show MenuRow;
import '../signal/search_screen.dart' show PersonTile;
import '../signal/signal_controller.dart';
import 'settings_controller.dart';

final _alertsAllowedProvider = FutureProvider.autoDispose<bool>((ref) => ref.watch(alertsProvider).isAllowed());

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(settingsProvider);
    final s = async.value;
    final allowed = ref.watch(_alertsAllowedProvider).value ?? false;
    Widget toggle(String label, String detail, String key, bool value) => MergeSemantics(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.page, vertical: Space.s),
            child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: Type.row), Text(detail, style: Type.small)])),
              const SizedBox(width: Space.m),
              Switch(value: value, onChanged: (v) => attempt(context, () => ref.read(settingsProvider.notifier).set(key, v))),
            ]),
          ),
        );
    Widget link(String label, VoidCallback onTap, {bool danger = false}) => Padding(padding: const EdgeInsets.symmetric(horizontal: Space.page), child: MenuRow(label, onTap, danger: danger));
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: s == null
          ? async.hasError ? MessageView.error(async.error!, onRetry: () => ref.invalidate(settingsProvider)) : const LoadingView()
          : ContentWidth(
              child: ListView(children: [
                const SectionHeader('Notifications'),
                toggle('Construction', 'When a facility is finished', 'notify_construction', s.construction),
                toggle('Research', 'When a project is complete', 'notify_research', s.research),
                toggle('Signal', 'Replies, mentions, likes, reposts and followers', 'notify_social', s.social),
                if (!allowed)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Space.page, Space.m, Space.page, 0),
                    child: EpochButton('Allow alerts on this device', tone: ButtonTone.quiet, detail: 'For construction and research', onPressed: () async {
                      final ok = await ref.read(alertsProvider).request();
                      ref.invalidate(_alertsAllowedProvider);
                      if (ok) {
                        await ref.read(homeProvider.notifier).refresh();
                      } else if (context.mounted) {
                        showMessage(context, 'Alerts are turned off for epoch in your device settings.');
                      }
                    }),
                  ),
                const SectionHeader('Privacy'),
                toggle('Show personal credits', 'On your public profile', 'show_wealth', s.showWealth),
                link('Blocked people', () => context.push('/settings/blocked')),
                const SectionHeader('About'),
                link('Community guidelines', () => context.push('/guidelines')),
                link('Licences', () => showLicensePage(context: context, applicationName: 'epoch')),
                const SectionHeader('Account'),
                link('Sign out', () async {
                  await ref.read(alertsProvider).clear();
                  if (context.mounted) await attempt(context, () => ref.read(supabaseProvider).auth.signOut());
                }),
                link('Delete account', () => context.push('/settings/delete'), danger: true),
                const SizedBox(height: Space.xxl),
              ]),
            ),
    );
  }
}

class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});
  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _name = TextEditingController(), _bio = TextEditingController();
  bool _filled = false;

  @override
  void dispose() {
    _name.dispose();
    _bio.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final username = ref.watch(sessionProvider).value?.profile?.username;
    if (username == null) return const Scaffold(body: LoadingView());
    final async = ref.watch(profileProvider(username));
    final p = async.value;
    if (p == null) {
      return Scaffold(appBar: AppBar(), body: async.hasError ? MessageView.error(async.error!, onRetry: () => ref.invalidate(profileProvider(username))) : const LoadingView());
    }
    if (!_filled) {
      _filled = true;
      _name.text = p.person.displayName;
      _bio.text = p.biography;
    }
    return FormPage(
      title: 'Edit profile',
      action: EpochButton('Save', onPressed: () async {
        final ok = await attempt(context, () => ref.read(apiProvider).call<Json>('update_profile', {'p_display_name': _name.text, 'p_biography': _bio.text}));
        if (!ok) return;
        ref
          ..invalidate(profileProvider(username))
          ..invalidate(postListProvider);
        if (context.mounted) context.pop();
      }),
      children: [
        Field(label: 'Display name', controller: _name, maxLength: 40, capitalization: TextCapitalization.words),
        const SizedBox(height: Space.s),
        Field(label: 'Biography', controller: _bio, maxLength: 280, maxLines: null, capitalization: TextCapitalization.sentences),
      ],
    );
  }
}

final _blockedProvider = FutureProvider.autoDispose<List<Person>>((ref) async => [for (final p in parseList(await ref.watch(apiProvider).call<List<dynamic>>('get_blocked'))) Person.fromJson(p)]);

class BlockedScreen extends ConsumerWidget {
  const BlockedScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: const Text('Blocked people')),
        body: switch (ref.watch(_blockedProvider)) {
          AsyncValue(:final value?) => value.isEmpty
              ? const MessageView(title: 'No one is blocked', body: 'You can block someone from their profile or any of their posts.')
              : ListView(children: [
                  for (final p in value)
                    PersonTile(p, trailing: TextAction('Unblock', onTap: () async {
                      await attempt(context, () => ref.read(signalActionsProvider).block(p.id, false));
                      ref.invalidate(_blockedProvider);
                    })),
                ]),
          AsyncValue(:final error?) => MessageView.error(error, onRetry: () => ref.invalidate(_blockedProvider)),
          _ => const LoadingView(),
        },
      );
}

class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({super.key});
  @override
  ConsumerState<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  final _confirm = TextEditingController();

  @override
  void initState() {
    super.initState();
    _confirm.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _confirm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final username = ref.watch(sessionProvider).value?.profile?.username ?? '';
    return FormPage(
      title: 'Delete your account',
      intro: 'Your profile, posts, personal credits and personal history are erased. This cannot be undone.\n\n'
          'Your civilization stays in the universe as a dormant record, without your name or its declaration.',
      action: EpochButton('Delete permanently', tone: ButtonTone.danger, onPressed: _confirm.text != username
          ? null
          : () async {
              final ok = await attempt(context, () => ref.read(apiProvider).call<void>('delete_account', {'p_username': username}));
              if (!ok) return;
              await ref.read(alertsProvider).clear();
              // The account no longer exists, so end the session on this device only.
              await ref.read(supabaseProvider).auth.signOut(scope: SignOutScope.local).then((_) {}, onError: (_) {});
              ref.invalidate(sessionProvider);
            }),
      children: [Field(label: 'Type $username to confirm', controller: _confirm)],
    );
  }
}
