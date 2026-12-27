import 'dart:ui' as ui;

import 'package:design_system/src/tokens/hive_tokens_context.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// Makes every [HiveStreamedText] below fade in the text it gains.
class HiveStreamedTextScope extends InheritedWidget {
  /// Creates the scope of one streamed document.
  const new({required this.shown, required super.child, super.key});

  /// Source text that was already on screen before the current update, or null
  /// when everything was.
  final String? shown;

  // Paragraphs read the scope only when they mount or gain text.
  @override
  bool updateShouldNotify(HiveStreamedTextScope oldWidget) => false;
}

/// Paragraph that fades in the text appended to it inside a
/// [HiveStreamedTextScope], and a plain [Text.rich] elsewhere.
///
/// The fade is a paint-only mask over the new characters, so it never lays the
/// text out again, moves it or disturbs a selection. It is skipped when
/// `MediaQuery.disableAnimations` is set.
class HiveStreamedText extends StatefulWidget {
  /// Creates a paragraph of [span].
  const new(this.span, {super.key});

  /// The text to show.
  final InlineSpan span;

  @override
  State<HiveStreamedText> createState() => _HiveStreamedTextState();
}

class _HiveStreamedTextState extends State<HiveStreamedText>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);
  final _FadingRanges _ranges = _FadingRanges();
  late final bool _streamed = _scope != null;
  int _length = 0;

  HiveStreamedTextScope? get _scope =>
      context.getInheritedWidgetOfExactType<HiveStreamedTextScope>();

  @override
  void initState() {
    super.initState();
    if (!_streamed) return;
    final text = widget.span.toPlainText();
    _length = text.length;
    // A paragraph can also mount because its Markdown changed kind, such as a
    // line that became a table header: that text was on screen already.
    if (_scope!.shown case final shown? when !shown.contains(text)) {
      _fadeFrom(0);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final motion = context.hiveMotion;
    _ranges
      ..duration = motion.medium
      ..curve = motion.standardCurve;
    if (MediaQuery.disableAnimationsOf(context) && !_ranges.isEmpty) {
      _ticker.stop();
      _ranges.clear();
    }
  }

  @override
  void didUpdateWidget(HiveStreamedText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_streamed || identical(oldWidget.span, widget.span)) return;
    final before = _length;
    _length = widget.span.toPlainText().length;
    if (_length > before &&
        _scope?.shown != null &&
        !MediaQuery.disableAnimationsOf(context)) {
      _fadeFrom(before);
    }
  }

  void _fadeFrom(int start) {
    if (!_ticker.isActive) {
      _ranges.elapsed = Duration.zero;
      _ticker.start();
    }
    _ranges.add((start: start, end: _length, since: _ranges.elapsed));
  }

  void _onTick(Duration elapsed) {
    _ranges.advance(elapsed);
    if (_ranges.isEmpty) _ticker.stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _ranges.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Text.rich(widget.span);
    return _streamed ? _FadeMask(ranges: _ranges, child: text) : text;
  }
}

typedef _FadingRange = ({int start, int end, Duration since});

/// Character ranges still fading in, with the clock they share.
class _FadingRanges extends ChangeNotifier {
  final List<_FadingRange> _ranges = <_FadingRange>[];
  Duration elapsed = Duration.zero;
  Duration duration = Duration.zero;
  Curve curve = Curves.linear;

  bool get isEmpty => _ranges.isEmpty;

  /// How much of each range is still hidden, from 1 to 0.
  List<({int start, int end, double hidden})> get hidden => [
    for (final (:start, :end, :since) in _ranges)
      (
        start: start,
        end: end,
        hidden:
            1 -
            curve.transform(
              ((elapsed - since).inMicroseconds / duration.inMicroseconds)
                  .clamp(0, 1),
            ),
      ),
  ];

  void add(_FadingRange range) {
    _ranges.add(range);
    notifyListeners();
  }

  void advance(Duration now) {
    elapsed = now;
    _ranges.removeWhere((range) => now - range.since >= duration);
    notifyListeners();
  }

  void clear() {
    _ranges.clear();
    notifyListeners();
  }
}

class _FadeMask extends SingleChildRenderObjectWidget {
  const new({required this.ranges, required super.child});

  final _FadingRanges ranges;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderHiveFadeMask._(ranges);
}

/// Hides part of the paragraph below it while new text fades in.
class RenderHiveFadeMask extends RenderProxyBox {
  new _(this._ranges);

  final _FadingRanges _ranges;
  bool _composited = false;

  /// How much of each new character range is still hidden, from 1 to 0.
  @visibleForTesting
  List<({int start, int end, double hidden})> get fading => _ranges.hidden;

  @override
  bool get alwaysNeedsCompositing => _composited;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _ranges.addListener(_onChanged);
    _onChanged();
  }

  @override
  void detach() {
    _ranges.removeListener(_onChanged);
    super.detach();
  }

  void _onChanged() {
    if (_composited == _ranges.isEmpty) {
      _composited = !_ranges.isEmpty;
      markNeedsCompositingBitsUpdate();
    }
    markNeedsPaint();
  }

  RenderParagraph? get _paragraph {
    RenderObject? node = child;
    while (node != null && node is! RenderParagraph) {
      RenderObject? next;
      node.visitChildren((child) => next ??= child);
      node = next;
    }
    return node as RenderParagraph?;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final paragraph = _paragraph;
    if (_ranges.isEmpty || paragraph == null) {
      super.paint(context, offset);
      return;
    }
    // An opaque shader mask only isolates the paragraph in its own layer, so
    // erasing the new characters does not erase what is behind them.
    const opaque = Color(0xFF000000);
    final bounds = offset & size;
    final isolated = ShaderMaskLayer(
      shader: ui.Gradient.linear(Offset.zero, const Offset(1, 0), const <Color>[
        opaque,
        opaque,
      ]),
      maskRect: bounds,
      blendMode: BlendMode.dstIn,
    );
    context.pushLayer(isolated, (context, offset) {
      super.paint(context, offset);
      for (final (:start, :end, :hidden) in _ranges.hidden) {
        final eraser = Paint()
          ..blendMode = BlendMode.dstOut
          ..color = opaque.withValues(alpha: hidden);
        final boxes = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: start, extentOffset: end),
          boxHeightStyle: ui.BoxHeightStyle.max,
        );
        for (final box in boxes) {
          context.canvas.drawRect(box.toRect().shift(offset), eraser);
        }
      }
    }, offset);
  }
}
