import '../utils/product_matcher.dart';

class VoiceCommandHandler {
  List findMatches({
    required String productName,
    required String intent,
    required List<dynamic> drafts,
    required List<dynamic> archivedProducts,
  }) {
    final sourceProducts = switch (intent) {
      'republish_product' => archivedProducts,
      'find_product' || 'share_product' => [...drafts, ...archivedProducts],
      _ => drafts,
    };

    return findMatchingProducts(
      productName,
      source: sourceProducts,
    );
  }

  bool hasAmbiguousMatches(List matches) {
    if (matches.length < 2) return false;

    return (matches[0]['_matchScore'] as double) -
            (matches[1]['_matchScore'] as double) <
        0.15;
  }

  bool canExecute({
    required String intent,
    required String? status,
  }) {
    return switch (intent) {
      'publish_product' => status == 'draft',
      'archive_product' => status == 'published',
      'republish_product' => status == 'archived',
      'share_product' => status == 'published',
      _ => true,
    };
  }
}