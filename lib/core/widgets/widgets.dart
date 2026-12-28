import 'dart:math' as math;
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../theme/tokens.dart';

enum ButtonTone { primary, quiet, danger }

class EpochButton extends StatefulWidget {
  const EpochButton(this.label, {super.key, required this.onPressed, this.tone = ButtonTone.primary, this.expand = true, this.detail});

  final String label;
  final String? detail;
  final FutureOr<void> Function()? onPressed;
  final ButtonTone tone;
  final bool expand;

  @override
  State<EpochButton> createState() => _EpochButtonState();
}

class _EpochButtonState extends State<EpochButton> {
  bool _busy = false;
  bool _down = false;

  Future<void> _run() async {
    if (_busy || widget.onPressed == null) return;
    final result = widget.onPressed!();
    if (result is Future) {
      setState(() => _busy = true);
      try {
        await result;
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final (bg, fg) = switch (widget.tone) {
      _ when !enabled => (Tone.raised, Tone.textFaint),
      ButtonTone.primary => (Tone.text, Tone.ground),
      ButtonTone.quiet => (const Color(0xFF283034), Tone.text),
      ButtonTone.danger => (Tone.loss, Tone.ground),
    };
    final label = Text(widget.label, textAlign: TextAlign.center, style: Type.row.copyWith(color: fg, fontVariations: const [FontVariation('wght', 650)]));
    return Semantics(
      button: true,
      enabled: enabled && !_busy,
      label: _busy ? '${widget.label}, in progress' : widget.label,
      excludeSemantics: true,
      onTap: enabled && !_busy ? _run : null,
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: enabled ? _run : null,
        child: Opacity(
          opacity: _down ? 0.7 : 1,
          child: Container(
            constraints: const BoxConstraints(minHeight: 46),
            width: widget.expand ? double.infinity : null,
            padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 10),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
            alignment: widget.expand ? Alignment.center : null,
            child: _busy
                ? SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
                : widget.detail == null
                    ? label
                    : Column(mainAxisSize: MainAxisSize.min, children: [
                        label,
                        Text(widget.detail!, textAlign: TextAlign.center, style: Type.caption.copyWith(color: fg.withValues(alpha: 0.75))),
                      ]),
          ),
        ),
      ),
    );
  }
}

/// A text-only action with a full-size touch target.
class TextAction extends StatelessWidget {
  const TextAction(this.label, {super.key, required this.onTap, this.color = Tone.accent, this.padding = const EdgeInsets.symmetric(vertical: 12)});
  final String label;
  final VoidCallback? onTap;
  final Color color;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(padding: padding, child: Text(label, style: Type.smallStrong.copyWith(color: color))),
          ),
        ),
      );
}

class Field extends StatelessWidget {
  const Field({
    super.key,
    required this.label,
    required this.controller,
    this.helper,
    this.error,
    this.obscure = false,
    this.autofocus = false,
    this.keyboard,
    this.autofill,
    this.maxLength,
    this.maxLines = 1,
    this.formatters,
    this.onSubmitted,
    this.onChanged,
    this.capitalization = TextCapitalization.none,
    this.action,
    this.prefix,
  });

  final String label;
  final TextEditingController controller;
  final String? helper;
  final String? error;
  final bool obscure;
  final bool autofocus;
  final TextInputType? keyboard;
  final Iterable<String>? autofill;
  final int? maxLength;
  final int? maxLines;
  final List<TextInputFormatter>? formatters;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final TextCapitalization capitalization;
  final TextInputAction? action;
  final String? prefix;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        obscureText: obscure,
        autofocus: autofocus,
        keyboardType: keyboard,
        autofillHints: autofill,
        maxLength: maxLength,
        maxLines: maxLines,
        inputFormatters: formatters,
        onSubmitted: onSubmitted,
        onChanged: onChanged,
        textCapitalization: capitalization,
        textInputAction: action,
        autocorrect: capitalization == TextCapitalization.sentences,
        enableSuggestions: capitalization == TextCapitalization.sentences,
        keyboardAppearance: Brightness.dark,
        style: Type.title.copyWith(fontVariations: const [FontVariation('wght', 500)]),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: Type.body.copyWith(color: Tone.textSoft),
          floatingLabelStyle: Type.small.copyWith(color: Tone.textSoft),
          helperText: helper,
          helperStyle: Type.caption,
          helperMaxLines: 3,
          errorText: error,
          errorStyle: Type.caption.copyWith(color: Tone.loss),
          errorMaxLines: 3,
          counterStyle: Type.caption,
          prefixText: prefix,
          prefixStyle: Type.title.copyWith(color: Tone.textFaint),
          contentPadding: const EdgeInsets.symmetric(vertical: 10),
          enabledBorder: const UnderlineInputBorder(borderSide: BorderSide(color: Tone.line)),
          focusedBorder: const UnderlineInputBorder(borderSide: BorderSide(color: Tone.accent, width: 1.5)),
          errorBorder: const UnderlineInputBorder(borderSide: BorderSide(color: Tone.loss)),
          focusedErrorBorder: const UnderlineInputBorder(borderSide: BorderSide(color: Tone.loss, width: 1.5)),
        ),
      );
}

/// Section title with an optional action. Sections are separated by space, not boxes.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(Space.page, Space.l, Space.page, Space.xs),
        child: Row(children: [
          Expanded(child: Semantics(header: true, child: Text(title, style: Type.heading))),
          if (action != null) TextAction(action!, onTap: onAction),
        ]),
      );
}

/// A thin progress line. [value] is clamped to 0..1.
class Meter extends StatelessWidget {
  const Meter(this.value, {super.key, this.color = Tone.accent, this.height = 3});
  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final v = value.isNaN ? 0.0 : value.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: Container(
        height: height,
        color: Tone.line,
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(widthFactor: v, heightFactor: 1, child: ColoredBox(color: color)),
      ),
    );
  }
}

class KeyValueRow extends StatelessWidget {
  const KeyValueRow(this.label, this.value, {super.key, this.valueColor, this.detail});
  final String label;
  final String value;
  final String? detail;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(label, style: Type.small.copyWith(fontSize: 15))),
          const SizedBox(width: Space.l),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: math.min(MediaQuery.sizeOf(context).width, Space.maxContent) * 0.52),
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(value, textAlign: TextAlign.right, style: Type.row.copyWith(fontSize: 15, color: valueColor)),
              if (detail != null) Text(detail!, textAlign: TextAlign.right, style: Type.caption),
            ]),
          ),
        ]),
      );
}

/// Equal-width text segments with an underline. Used for feeds and account switching.
class Segments<T> extends StatelessWidget {
  const Segments({super.key, required this.options, required this.value, required this.onChanged, this.scrollable = false});
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final children = [
      for (final e in options.entries)
        Semantics(
          button: true,
          selected: e.key == value,
          child: InkWell(
            onTap: () {
              if (e.key != value) HapticFeedback.selectionClick();
              onChanged(e.key);
            },
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              alignment: Alignment.center,
              padding: EdgeInsets.symmetric(horizontal: scrollable ? 0 : 4),
              margin: EdgeInsets.only(right: scrollable ? Space.xl : 0),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(width: 2, color: e.key == value ? Tone.accent : Colors.transparent))),
              child: Text(e.value,
                  textAlign: TextAlign.center,
                  style: Type.smallStrong.copyWith(fontSize: 15, color: e.key == value ? Tone.text : Tone.textFaint)),
            ),
          ),
        ),
    ];
    return DecoratedBox(
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Tone.line, width: 0.5))),
      child: scrollable
          ? SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: Space.page),
              child: Row(children: children))
          : Row(children: [for (final c in children) Expanded(child: c)]),
    );
  }
}

class LoadingView extends StatelessWidget {
  const LoadingView({super.key});
  @override
  Widget build(BuildContext context) => const Center(
        child: SizedBox.square(dimension: 22, child: CircularProgressIndicator.adaptive(strokeWidth: 2, valueColor: AlwaysStoppedAnimation(Tone.textFaint), backgroundColor: Tone.textFaint, semanticsLabel: 'Loading')),
      );
}

class MessageView extends StatelessWidget {
  const MessageView({super.key, required this.title, required this.body, this.action, this.onAction});
  final String title;
  final String body;
  final String? action;
  final FutureOr<void> Function()? onAction;

  factory MessageView.error(Object error, {required FutureOr<void> Function() onRetry}) {
    final e = AppError.from(error);
    return MessageView(title: e.isOffline ? 'No connection' : 'This did not load', body: e.message, action: 'Try again', onAction: onRetry);
  }

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Space.xxl),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: Type.title),
              const SizedBox(height: Space.s),
              Text(body, style: Type.body.copyWith(color: Tone.textSoft)),
              if (action != null) ...[
                const SizedBox(height: Space.xl),
                EpochButton(action!, onPressed: onAction, expand: false, tone: ButtonTone.quiet),
              ],
            ]),
          ),
        ),
      );
}

/// Centres page content on wide screens.
class ContentWidth extends StatelessWidget {
  const ContentWidth({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: Space.maxContent), child: child),
      );
}

void showMessage(BuildContext context, String message) {
  final m = ScaffoldMessenger.maybeOf(context);
  m?..hideCurrentSnackBar()..showSnackBar(SnackBar(content: Text(message)));
}

/// Runs a command, showing the server's explanation if it is refused.
Future<bool> attempt(BuildContext context, Future<void> Function() run, {String? success}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  void say(String text) => messenger?..hideCurrentSnackBar()..showSnackBar(SnackBar(content: Text(text)));
  try {
    await run();
    if (success != null) say(success);
    return true;
  } catch (e) {
    HapticFeedback.heavyImpact();
    say(AppError.from(e).message);
    return false;
  }
}

Future<T?> showEpochSheet<T>(BuildContext context, WidgetBuilder builder) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      elevation: 0,
      builder: (c) => ScaffoldMessenger(
        child: Builder(
          builder: (c) => Scaffold(
            backgroundColor: Colors.transparent,
            resizeToAvoidBottomInset: true,
            // The scaffold fills the screen so messages can appear over the sheet; the space above it dismisses.
            body: SizedBox.expand(
              child: Stack(alignment: Alignment.bottomCenter, children: [
              Positioned.fill(
                child: Semantics(
                  label: 'Close',
                  button: true,
                  child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => Navigator.of(c).pop()),
                ),
              ),
              Material(
                color: Tone.raised,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                clipBehavior: Clip.antiAlias,
                child: SafeArea(
                  top: false,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(Space.page, Space.m, Space.page, Space.l),
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: Tone.line, borderRadius: BorderRadius.circular(2)))),
                      const SizedBox(height: Space.l),
                      builder(c),
                    ]),
                  ),
                ),
              ),
            ]),
            ),
          ),
        ),
      ),
    );

Future<bool> confirm(BuildContext context, {required String title, required String body, required String action, bool danger = false}) async =>
    await showEpochSheet<bool>(
      context,
      (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title, style: Type.title),
        const SizedBox(height: Space.s),
        Text(body, style: Type.body.copyWith(color: Tone.textSoft)),
        const SizedBox(height: Space.xl),
        EpochButton(action, tone: danger ? ButtonTone.danger : ButtonTone.primary, onPressed: () => Navigator.pop(c, true)),
        const SizedBox(height: Space.s),
        EpochButton('Cancel', tone: ButtonTone.quiet, onPressed: () => Navigator.pop(c, false)),
      ]),
    ) ??
    false;

/// Keeps the clock and battery readable once content scrolls beneath them.
class StatusBarShade extends StatefulWidget {
  const StatusBarShade({super.key, required this.child});
  final Widget child;
  @override
  State<StatusBarShade> createState() => _StatusBarShadeState();
}

class _StatusBarShadeState extends State<StatusBarShade> {
  bool _on = false;
  @override
  Widget build(BuildContext context) => NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) {
          final on = n.metrics.axis == Axis.vertical && n.metrics.pixels > 40;
          if (n.depth == 0 && on != _on) setState(() => _on = on);
          return false;
        },
        child: Stack(children: [
          widget.child,
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: MediaQuery.paddingOf(context).top,
            child: IgnorePointer(
              child: AnimatedOpacity(opacity: _on ? 1 : 0, duration: const Duration(milliseconds: 160), child: const ColoredBox(color: Tone.ground)),
            ),
          ),
        ]),
      );
}

/// A tappable row that screen readers announce as a button.
class TapRow extends StatelessWidget {
  const TapRow({super.key, required this.onTap, required this.child, this.borderRadius});
  final VoidCallback? onTap;
  final Widget child;
  final BorderRadius? borderRadius;
  @override
  Widget build(BuildContext context) => Semantics(button: onTap != null, child: InkWell(onTap: onTap, borderRadius: borderRadius, child: child));
}

/// A compact rounded action, for following, publishing and editing.
class PillButton extends StatelessWidget {
  const PillButton(this.label, {super.key, required this.onTap, this.filled = true});
  final String label;
  final VoidCallback? onTap;
  final bool filled;
  @override
  Widget build(BuildContext context) {
    final on = onTap != null;
    return Semantics(
      button: true,
      enabled: on,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: on
            ? () {
                HapticFeedback.lightImpact();
                onTap!();
              }
            : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Container(
              constraints: const BoxConstraints(minHeight: 34),
              padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 7),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(17),
                color: filled ? (on ? Tone.text : Tone.pressed) : null,
                border: filled ? null : Border.all(color: const Color(0xFF3D474C)),
              ),
              child: Text(label, style: Type.smallStrong.copyWith(color: filled ? (on ? Tone.ground : Tone.textFaint) : Tone.text)),
            ),
          ),
        ),
      ),
    );
  }
}
