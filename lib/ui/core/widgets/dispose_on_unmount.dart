import 'package:flutter/widgets.dart';

/// Owns controllers created for a dialog or bottom sheet and disposes them
/// only when the route's widgets are really gone.
///
/// Disposing in `showDialog(...).whenComplete(...)` is unsafe: the future
/// completes as soon as the route is popped, while the exit animation still
/// rebuilds the [TextField]s that use the controllers. That threw
/// "A TextEditingController was used after being disposed", and the aborted
/// unmount then crashed the whole app with
/// `'_dependents.isEmpty': is not true` (framework.dart line 6271).
///
/// Wrap the route content with this widget instead:
///
/// ```dart
/// showDialog<void>(
///   context: context,
///   builder: (ctx) => DisposeOnUnmount(
///     notifiers: <ChangeNotifier>[nameCtrl, phoneCtrl],
///     child: AlertDialog(...),
///   ),
/// );
/// ```
///
/// Children are unmounted before their parent, so every widget that listens
/// to the controllers has already detached when they are disposed here.
class DisposeOnUnmount extends StatefulWidget {
  const DisposeOnUnmount({
    super.key,
    required this.notifiers,
    required this.child,
  });

  final List<ChangeNotifier> notifiers;
  final Widget child;

  @override
  State<DisposeOnUnmount> createState() => _DisposeOnUnmountState();
}

class _DisposeOnUnmountState extends State<DisposeOnUnmount> {
  final Set<ChangeNotifier> _owned = <ChangeNotifier>{};

  @override
  void initState() {
    super.initState();
    _owned.addAll(widget.notifiers);
  }

  @override
  void didUpdateWidget(DisposeOnUnmount oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The route builder may run again with the same controllers; keep the
    // union so nothing is leaked or disposed twice.
    _owned.addAll(widget.notifiers);
  }

  @override
  void dispose() {
    for (final notifier in _owned) {
      notifier.dispose();
    }
    _owned.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
