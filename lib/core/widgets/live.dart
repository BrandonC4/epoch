import 'dart:async';

import 'package:flutter/widgets.dart';

/// Rebuilds a small subtree on a shared four-per-second beat. One timer serves every live figure,
/// and it stops when none are on screen or the app is in the background.
class Live extends StatefulWidget {
  const Live({super.key, required this.builder});
  final Widget Function(BuildContext context) builder;

  @override
  State<Live> createState() => _LiveState();
}

class _LiveState extends State<Live> {
  bool _listening = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Off-screen tabs disable tickers; live figures follow the same signal.
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible && !_listening) {
      _Beat.instance.addListener(_tick);
      _listening = true;
    } else if (!visible && _listening) {
      _Beat.instance.removeListener(_tick);
      _listening = false;
    }
  }

  void _tick() => setState(() {});

  @override
  void dispose() {
    if (_listening) _Beat.instance.removeListener(_tick);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

class _Beat extends ChangeNotifier {
  _Beat._();
  static final instance = _Beat._();
  Timer? _timer;

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _timer ??= Timer.periodic(const Duration(milliseconds: 250), (_) {
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == null || state == AppLifecycleState.resumed) notifyListeners();
    });
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) {
      _timer?.cancel();
      _timer = null;
    }
  }
}
