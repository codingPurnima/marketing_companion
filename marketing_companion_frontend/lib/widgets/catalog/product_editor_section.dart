import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../../l10n/ui_text.dart';

class ProductEditorSection extends StatefulWidget {
  final TextEditingController titleController;
  final TextEditingController descriptionController;
  final TextEditingController categoryController;
  final TextEditingController priceController;

  final bool loading;
  final String? editingProductId;
  final String? savedProductId;
  final Uint8List? selectedImageBytes;

  final String? originalImageUrl;
  final String? enhancedImageUrl;
  final String selectedImageVersion;

  final VoidCallback onPickImage;
  final VoidCallback onRemoveImage;
  final VoidCallback onSave;
  final VoidCallback onCancelEditing;
  final VoidCallback onTestImageEnhancement;
  final VoidCallback onSelectOriginal;
  final VoidCallback onSelectEnhanced;

  final bool canTestEnhancement;

  final TextEditingController materialsCostController;
  final TextEditingController laborHoursController;
  final TextEditingController laborRateController;
  final TextEditingController packagingCostController;
  final TextEditingController overheadCostController;

  final Map<String, dynamic>? priceSuggestion;
  final bool suggestingPrice;
  final VoidCallback onRecalculatePrice;
  final VoidCallback onApplySuggestedPrice;

  final VoidCallback onDeleteSavedImage;

  const ProductEditorSection({
    super.key,
    required this.titleController,
    required this.descriptionController,
    required this.categoryController,
    required this.priceController,
    required this.loading,
    required this.editingProductId,
    required this.savedProductId,
    required this.selectedImageBytes,
    required this.originalImageUrl,
    required this.enhancedImageUrl,
    required this.selectedImageVersion,
    required this.onPickImage,
    required this.onRemoveImage,
    required this.onSave,
    required this.onCancelEditing,
    required this.canTestEnhancement,
    required this.onTestImageEnhancement,
    required this.onSelectOriginal,
    required this.onSelectEnhanced,
    required this.laborHoursController,
    required this.laborRateController,
    required this.materialsCostController,
    required this.onApplySuggestedPrice,
    required this.onRecalculatePrice,
    required this.overheadCostController,
    required this.packagingCostController,
    required this.priceSuggestion,
    required this.suggestingPrice,
    required this.onDeleteSavedImage,
  });

  @override
  State<ProductEditorSection> createState() => _ProductEditorSectionState();
}

class _ProductEditorSectionState extends State<ProductEditorSection> {
  Widget _buildPriceSuggestionCard(BuildContext context) {
    final suggestion = widget.priceSuggestion!;
    final suggested = suggestion['suggested_price_inr'];
    final minPrice = suggestion['min_price_inr'];
    final maxPrice = suggestion['max_price_inr'];
    final costFloor = suggestion['cost_floor_inr'];
    final rationale = suggestion['rationale']?.toString() ?? '';
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.secondaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.sell_outlined, size: 18, color: colorScheme.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Suggested Price: ₹${suggested ?? '-'}',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Recalculate price suggestion',
                onPressed: widget.loading || widget.suggestingPrice
                    ? null
                    : widget.onRecalculatePrice,
                icon: widget.suggestingPrice
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh, size: 20),
              ),
            ],
          ),
          Text(
            'Fair market range: ₹${minPrice ?? '-'} – ₹${maxPrice ?? '-'}'
            '${costFloor != null && (costFloor as num) > 0 ? '  •  Cost floor: ₹$costFloor' : ''}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (rationale.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(rationale, style: Theme.of(context).textTheme.bodySmall),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              FilledButton.tonalIcon(
                onPressed: widget.loading || suggested == null
                    ? null
                    : widget.onApplySuggestedPrice,
                icon: const Icon(Icons.check, size: 18),
                label: Text('Use ₹$suggested'),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Or edit the price box above directly.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = (String key) => UiText.get(context, key);
    final isEditing = widget.editingProductId != null;
    final hasUploadedImage = widget.originalImageUrl != null;
    final hasEnhancedImage = widget.enhancedImageUrl != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isEditing ? t('viewEdit') : t('reviewDraft'),
          style: Theme.of(context).textTheme.titleLarge,
        ),

        const SizedBox(height: 12),

        TextField(
          controller: widget.titleController,
          decoration: InputDecoration(labelText: t('productTitle')),
        ),

        const SizedBox(height: 12),

        TextField(
          controller: widget.descriptionController,
          minLines: 2,
          maxLines: 5,
          decoration: InputDecoration(labelText: t('description')),
        ),

        const SizedBox(height: 12),

        DropdownButtonFormField<String>(
          initialValue: widget.categoryController.text.isNotEmpty
              ? widget.categoryController.text
              : 'other',
          decoration: InputDecoration(labelText: t('category')),
          items: [
            DropdownMenuItem(value: 'pottery', child: Text(t('pottery'))),
            DropdownMenuItem(value: 'textiles', child: Text(t('textiles'))),
            DropdownMenuItem(value: 'weaving', child: Text(t('weaving'))),
            DropdownMenuItem(value: 'woodwork', child: Text(t('woodwork'))),
            DropdownMenuItem(value: 'metalwork', child: Text(t('metalwork'))),
            DropdownMenuItem(value: 'jewelry', child: Text(t('jewelry'))),
            DropdownMenuItem(value: 'paintings', child: Text(t('paintings'))),
            DropdownMenuItem(value: 'other', child: Text(t('other'))),
          ],
          onChanged: widget.loading
              ? null
              : (value) {
                  if (value != null) {
                    setState(() {
                      widget.categoryController.text = value;
                    });
                  }
                },
        ),

        const SizedBox(height: 12),

        TextField(
          controller: widget.priceController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: t('priceOptional'),
            prefixText: '₹ ',
          ),
        ),

        const SizedBox(height: 12),

        // Collapsible Investment & Effort Inputs
        Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            leading: const Icon(Icons.calculate_outlined, size: 20),
            title: Text(
              'Investment & Cost Breakdown',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            subtitle: const Text(
              'Tap to enter materials, labor & overhead',
              style: TextStyle(fontSize: 12),
            ),
            childrenPadding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: widget.materialsCostController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Materials (₹)',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: widget.laborHoursController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Labor Hours',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: widget.laborRateController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Hourly Rate (₹)',
                        hintText: 'Auto',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: widget.packagingCostController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Packaging (₹)',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: widget.overheadCostController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Transport / Overhead (₹)',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton.icon(
                  onPressed: widget.loading || widget.suggestingPrice
                      ? null
                      : widget.onRecalculatePrice,
                  icon: widget.suggestingPrice
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_graph, size: 18),
                  label: const Text('Suggest Price'),
                ),
              ),
            ],
          ),
        ),

        if (widget.priceSuggestion != null) ...[
          const SizedBox(height: 12),
          _buildPriceSuggestionCard(context),
        ],

        const SizedBox(height: 20),

        Text(t('images'), style: Theme.of(context).textTheme.titleMedium),

        const SizedBox(height: 8),

        OutlinedButton.icon(
          onPressed: widget.loading ? null : widget.onPickImage,
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: Text(
            widget.selectedImageBytes == null
                ? t('chooseImage')
                : t('changeImage'),
          ),
        ),

        if (widget.selectedImageBytes != null) ...[
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.memory(
              widget.selectedImageBytes!,
              height: 210,
              width: double.infinity,
              fit: BoxFit.contain,
            ),
          ),
          TextButton.icon(
            onPressed: widget.loading ? null : widget.onRemoveImage,
            icon: const Icon(Icons.delete_outline),
            label: Text(t('removeImage')),
          ),
          Text(t('uploadLater'), style: TextStyle(fontSize: 12)),
        ],

        if (widget.selectedImageBytes == null && hasUploadedImage) ...[
          const SizedBox(height: 16),

          Text(t('comparison'), style: Theme.of(context).textTheme.titleSmall),

          const SizedBox(height: 10),

          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _buildImageOption(
                  label: 'Original',
                  imageUrl: widget.originalImageUrl!,
                  selected: widget.selectedImageVersion == 'original',
                  enabled: !widget.loading,
                  onTap: widget.onSelectOriginal,
                ),
              ),

              if (hasEnhancedImage) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: _buildImageOption(
                    label: 'Enhanced',
                    imageUrl: widget.enhancedImageUrl!,
                    selected: widget.selectedImageVersion == 'enhanced',
                    enabled: !widget.loading,
                    onTap: widget.onSelectEnhanced,
                  ),
                ),
              ],
            ],
          ),

          if (!hasEnhancedImage)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                t('noEnhanced'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),

          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: widget.loading ? null : widget.onDeleteSavedImage,
            icon: const Icon(Icons.delete_outline),
            label: Text(t('removeImage')),
          ),
        ],

        const SizedBox(height: 16),

        if (widget.canTestEnhancement)
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: widget.loading ? null : widget.onTestImageEnhancement,
              icon: const Icon(Icons.auto_awesome),
              label: Text(t('enhanceImage')),
            ),
          ),

        const SizedBox(height: 8),

        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: widget.loading ? null : widget.onSave,
            child: Text(
              isEditing
                  ? t('updateProduct')
                  : widget.savedProductId != null
                  ? t('retryUpload')
                  : t('saveDraft'),
            ),
          ),
        ),

        if (isEditing)
          TextButton(
            onPressed: widget.loading ? null : widget.onCancelEditing,
            child: Text(t('cancelEditing')),
          ),
      ],
    );
  }

  Widget _buildImageOption({
    required String label,
    required String imageUrl,
    required bool selected,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    final t = (String key) => UiText.get(context, key);
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: AspectRatio(
              aspectRatio: 1,
              child: Image.network(
                imageUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) =>
                    const Center(child: Icon(Icons.broken_image_outlined)),
                loadingBuilder: (context, child, progress) {
                  if (progress == null) return child;
                  return const Center(child: CircularProgressIndicator());
                },
              ),
            ),
          ),

          const SizedBox(height: 6),

          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              if (selected)
                const Icon(Icons.check_circle, color: Colors.green, size: 18),
            ],
          ),

          Text(
            selected ? t('selected') : t('tapSelect'),
            style: const TextStyle(fontSize: 11),
          ),
        ],
      ),
    );
  }
}
