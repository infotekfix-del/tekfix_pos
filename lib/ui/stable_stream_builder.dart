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

  @override
  void didUpdateWidget(covariant StableStreamBuilder<T> old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) _stream = widget.create();
  }

  @override
  Widget build(BuildContext context) =>
      StreamBuilder<T>(stream: _stream, builder: widget.builder);
}
