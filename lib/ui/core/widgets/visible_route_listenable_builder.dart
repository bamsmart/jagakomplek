import 'package:flutter/widgets.dart';

/// Like [ListenableBuilder], but only rebuilds while its route is the top
/// (visible) route of its navigator (audit #20).
///
/// Every screen listens to the whole repository, so one `notifyListeners()`
/// used to rebuild every page in the stack, including the ones fully covered
/// by the page on top. Here a covered page only remembers that it is stale and
/// rebuilds once, when it becomes the current route again (e.g. after a pop).
/// Pages outside any [ModalRoute] behave exactly like [ListenableBuilder].
class VisibleRouteListenableBuilder extends StatefulWidget {
  const VisibleRouteListenableBuilder({
    super.key,
    required this.listenable,
    required this.builder,
  });

  final Listenable listenable;
  final WidgetBuilder builder;

  @override
  State<VisibleRouteListenableBuilder> createState() =>
      _VisibleRouteListenableBuilderState();
}

class _VisibleRouteListenableBuilderState
    extends State<VisibleRouteListenableBuilder> {
  bool _isCurrent = true;

  @override
  void initState() {
    super.initState();
    widget.listenable.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(VisibleRouteListenableBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.listenable != widget.listenable) {
      oldWidget.listenable.removeListener(_onChanged);
      widget.listenable.addListener(_onChanged);
    }
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    // A covered page skips the rebuild; becoming current again changes the
    // ModalRoute dependency below, which rebuilds it with fresh data.
    if (_isCurrent && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    _isCurrent = ModalRoute.isCurrentOf(context) ?? true;
    return widget.builder(context);
  }
}
