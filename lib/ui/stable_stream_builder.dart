import 'dart:async';

import 'package:flutter/widgets.dart';

/// StreamBuilder that opens its stream once per [id]. A stream created inside
/// build() closes and re-opens the cloud query on every redraw.
class StableStreamBuilder<T> extends StatefulWidget {
  final Object id;
  final Stream<T> Function() create;
  final AsyncWidgetBuilder<T> builder;
  const StableStreamBuilder(
      {super.key,
      required this.id,
      required this.create,
      required this.builder});

  @override
  State<StableStreamBuilder<T>> createState() => _StableStreamBuilderState<T>();
}

class _StableStreamBuilderState<T> extends State<StableStreamBuilder<T>> {
  late Stream<T> _stream = widget.create();
  Timer? _retry;

  void _open() {
    _retry?.cancel();
    _retry = null;
    _stream = widget.create();
  }

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant StableStreamBuilder<T> old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) _open();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<T>(
      stream: _stream,
      builder: (context, snap) {
        // A cloud query is dead after an error: open it again.
        if (snap.hasError) {
          _retry ??= Timer(const Duration(seconds: 10), () => setState(_open));
        }
        return widget.builder(context, snap);
      });
}
