class VoiceCommandResult {
  final String intent;
  final String? productQuery;
  final String? catalogText;
  final VoiceCommandUpdates? updates;
  final String? assistantReply;
  final double confidence;
  final String responseLanguage;
  final bool needsClarification;
  final String? clarificationQuestion;

  const VoiceCommandResult({
    required this.intent,
    this.productQuery,
    this.catalogText,
    this.updates,
    this.assistantReply,
    required this.confidence,
    required this.responseLanguage,
    required this.needsClarification,
    this.clarificationQuestion,
  });

  factory VoiceCommandResult.fromJson(Map<String, dynamic> json) {
    return VoiceCommandResult(
      intent: json['intent']?.toString() ?? 'unknown',
      productQuery: json['product_query']?.toString(),
      catalogText: json['catalog_text']?.toString(),
      updates: json['updates'] is Map
          ? VoiceCommandUpdates.fromJson(
              Map<String, dynamic>.from(json['updates']),
            )
          : null,
      assistantReply: json['assistant_reply']?.toString(),
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
      responseLanguage:
          json['response_language']?.toString() ?? 'unknown',
      needsClarification: json['needs_clarification'] == true,
      clarificationQuestion:
          json['clarification_question']?.toString(),
    );
  }
}

class VoiceCommandUpdates {
  final String? title;
  final String? description;
  final String? category;
  final double? price;
  final double? materialsCostInr;
  final double? laborHours;
  final double? laborRateInrPerHr;
  final double? packagingCostInr;
  final double? overheadCostInr;

  const VoiceCommandUpdates({
    this.title,
    this.description,
    this.category,
    this.price,
    this.materialsCostInr,
    this.laborHours,
    this.laborRateInrPerHr,
    this.packagingCostInr,
    this.overheadCostInr,
  });

  factory VoiceCommandUpdates.fromJson(Map<String, dynamic> json) {
    return VoiceCommandUpdates(
      title: json['title']?.toString(),
      description: json['description']?.toString(),
      category: json['category']?.toString(),
      price: (json['price'] as num?)?.toDouble(),
      materialsCostInr: (json['materials_cost_inr'] as num?)?.toDouble(),
      laborHours: (json['labor_hours'] as num?)?.toDouble(),
      laborRateInrPerHr: (json['labor_rate_inr_per_hr'] as num?)?.toDouble(),
      packagingCostInr: (json['packaging_cost_inr'] as num?)?.toDouble(),
      overheadCostInr: (json['overhead_cost_inr'] as num?)?.toDouble(),
    );
  }
}