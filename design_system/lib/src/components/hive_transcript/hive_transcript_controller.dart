part of '../hive_transcript_view.dart';

/// Holds the ordered [HiveTranscriptBlock]s of a [HiveTranscriptView] and
/// supports in-place updates by block id.
class HiveTranscriptController extends ChangeNotifier {
  /// Creates a controller, optionally seeded with [initialBlocks].
  new({
    Iterable<HiveTranscriptBlock> initialBlocks = const <HiveTranscriptBlock>[],
  }) {
    initialBlocks.forEach(_upsertOne);
  }

  final List<HiveTranscriptBlock> _blocks = <HiveTranscriptBlock>[];
  final Map<String, int> _indexById = <String, int>{};

  /// The current blocks in display order.
  UnmodifiableListView<HiveTranscriptBlock> get blocks =>
      UnmodifiableListView<HiveTranscriptBlock>(_blocks);

  /// Number of blocks.
  int get length => _blocks.length;

  /// Whether there are no blocks.
  bool get isEmpty => _blocks.isEmpty;

  /// Replaces the existing block with the same `id` in place, or appends it.
  void upsert(HiveTranscriptBlock block) {
    _upsertOne(block);
    notifyListeners();
  }

  /// Upserts all [blocks] and notifies listeners once.
  void upsertAll(Iterable<HiveTranscriptBlock> blocks) {
    blocks.forEach(_upsertOne);
    notifyListeners();
  }

  /// Removes every block.
  void clear() {
    _blocks.clear();
    _indexById.clear();
    notifyListeners();
  }

  void _upsertOne(HiveTranscriptBlock block) {
    final existing = _indexById[block.id];
    if (existing != null) {
      _blocks[existing] = block;
    } else {
      _indexById[block.id] = _blocks.length;
      _blocks.add(block);
    }
  }
}
