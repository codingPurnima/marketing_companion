import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/catalog_service.dart';
import '../services/image_service.dart';
import '../services/speech_service.dart';

Future<void> generateCatalogDraft({
  required CatalogService catalogService,
  required TextEditingController inputController,
  required TextEditingController titleController,
  required TextEditingController descriptionController,
  required TextEditingController categoryController,
  required TextEditingController priceController,
  required Future<void> Function(Future<void> Function() action) runAction,
  required SpeechService speechService,
  required void Function(Map<String, dynamic>? draft) updateGeneratedDraft,
  required void Function(String message) updateMessage,
}) async {
  if (inputController.text.trim().isEmpty) {
    const msg = 'Please describe your product first.';
    updateMessage(msg);
    await speechService.speak(msg);
    return;
  }

  await runAction(() async {
    final result = await catalogService.generateCatalog(
      inputController.text.trim(),
    );

    final draft = Map<String, dynamic>.from(result as Map);

    titleController.text = draft['title']?.toString() ?? '';
    descriptionController.text = draft['description']?.toString() ?? '';
    categoryController.text = draft['category']?.toString() ?? 'other';
    priceController.text = draft['price_inr']?.toString() ?? '';

    final explicitPrice = draft['price_inr'];
    final suggestedPrice = draft['price_suggestion'] is Map
        ? (draft['price_suggestion'] as Map)['suggested_price_inr']
        : null;
    final initialPrice = explicitPrice ?? suggestedPrice;
    priceController.text = initialPrice?.toString() ?? '';

    updateGeneratedDraft(draft);
    updateMessage('Catalog generated. Review the fields before saving.');
    await speechService.speakCatalogSummary(draft);
  });
}

Future<void> saveCatalogDraft({
  required CatalogService catalogService,
  required ImageService imageService,
  required TextEditingController inputController,
  required TextEditingController titleController,
  required TextEditingController descriptionController,
  required TextEditingController categoryController,
  required TextEditingController priceController,
  required Future<void> Function(Future<void> Function() action) runAction,
  required Future<void> Function() loadDrafts,
  required void Function(String message) updateMessage,
  required void Function(void Function()) updateState,
  required void Function() onProductUpdated,
  required Future<void> Function(String productId) uploadProductImage,
  required String? editingProductId,
  required String? savedProductId,
  required XFile? selectedImage,
  required Uint8List? selectedImageBytes,
  required Map<String, dynamic>? generatedDraft,
  required void Function(String? value) setSavedProductId,
  required void Function(String? value) setEditingProductId,
  required void Function(XFile? value) setSelectedImage,
  required void Function(Uint8List? value) setSelectedImageBytes,
  required void Function(Map<String, dynamic>? value) setGeneratedDraft,
}) async {
  await runAction(() async {
    final title = titleController.text.trim();
    final description = descriptionController.text.trim();
    final category = categoryController.text.trim();
    final priceText = priceController.text.trim();

    if (title.isEmpty || description.isEmpty) {
      throw Exception('Title and description are required.');
    }

    const categories = {
      'pottery',
      'textiles',
      'weaving',
      'woodwork',
      'metalwork',
      'jewelry',
      'paintings',
      'other',
    };

    if (!categories.contains(category)) {
      throw Exception('Choose a valid catalog category.');
    }

    final double? price = priceText.isEmpty ? null : double.tryParse(priceText);

    if (priceText.isNotEmpty && (price == null || price < 0)) {
      throw Exception('Enter a valid non-negative price.');
    }

    if (editingProductId != null) {
      final productId = editingProductId;

      // Replace the image only if the artisan selected a new one.
      if (selectedImage != null && selectedImageBytes != null) {
        await uploadProductImage(productId);
      }

      // Update the product details.
      await catalogService.updateDraft(
        productId: productId,
        title: title,
        description: description,
        category: category,
        price: price,
      );

      // Refresh catalog data before navigating home.
      await loadDrafts();

      updateState(() {
        setEditingProductId(null);
        setSelectedImage(null);
        setSelectedImageBytes(null);

        titleController.clear();
        descriptionController.clear();
        categoryController.text = 'other';
        priceController.clear();

        updateMessage('Product updated successfully.');
        onProductUpdated();
      });

      return;
    }

    var productId = savedProductId;

    if (productId == null) {
      final result = await catalogService.createDraft(
        title: title,
        description: description,
        category: category,
        materials: generatedDraft?['materials'] ?? [],
        tags: generatedDraft?['tags'] ?? [],
        price: price,
      );

      if (result is! Map || result['id'] == null) {
        throw Exception(
          'The draft response did not contain a product ID. '
          'Check the backend response before retrying.',
        );
      }

      productId = result['id'].toString();
      setSavedProductId(productId);
    }

    if (selectedImage != null && selectedImageBytes != null) {
      await uploadProductImage(productId);

      updateState(() {
        setSavedProductId(null);
        setEditingProductId(null);
        inputController.clear();
        titleController.clear();
        descriptionController.clear();
        categoryController.text = 'other';
        priceController.clear();
        setGeneratedDraft(null);
        setSelectedImage(null);
        setSelectedImageBytes(null);
        updateMessage('Draft saved and image uploaded successfully.');
      });
    } else {
      updateState(() {
        setSavedProductId(null);
        setEditingProductId(null);
        inputController.clear();
        titleController.clear();
        descriptionController.clear();
        categoryController.text = 'other';
        priceController.clear();
        setGeneratedDraft(null);
        updateMessage('Draft saved successfully.');
      });
    }

    await loadDrafts();
  });
}

Future<void> loadCatalogDrafts({
  required CatalogService catalogService,
  required ImageService imageService,
  required Future<void> Function() loadArchivedProducts,
  required void Function({
    required List<dynamic> drafts,
    required Map<String, String> draftImageUrls,
    required Map<String, String> draftImagePaths,
    required Map<String, String> draftImageIds,
    required Map<String, Map<String, dynamic>> draftImageComparisons,
  })
  updateCatalogState,
}) async {
  final result = await catalogService.getDrafts();

  final urls = <String, String>{};
  final paths = <String, String>{};
  final imageIds = <String, String>{};
  final comparisons = <String, Map<String, dynamic>>{};

  // Collect valid product IDs.
  final productIds = result
      .where((item) => item is Map && item['id'] != null)
      .map((item) => item['id'].toString())
      .toList();

  // Fetch image records for all products in one database query.
  final imageRows = await imageService.getProductImagesForProducts(productIds);

  // Group all image records by product ID.
  final imagesByProduct = <String, List<Map<String, dynamic>>>{};

  for (final image in imageRows) {
    final productId = image['product_id']?.toString();
    if (productId == null) continue;

    imagesByProduct.putIfAbsent(productId, () => []).add(image);
  }

  // Preserve the existing behavior: use the first image by sort_order.
  final productsWithImages = <MapEntry<String, Map<String, dynamic>>>[];

  for (final productId in productIds) {
    final images = imagesByProduct[productId];

    if (images == null || images.isEmpty) continue;

    final image = images.first;
    final imageId = image['id']?.toString();
    final path = image['storage_path']?.toString();

    if (imageId == null || path == null) continue;

    imageIds[productId] = imageId;
    paths[productId] = path;

    productsWithImages.add(MapEntry(productId, image));
  }

  // Fetch independent image comparisons concurrently.
  await Future.wait(
    productsWithImages.map((entry) async {
      final productId = entry.key;
      final image = entry.value;
      final imageId = image['id'].toString();

      try {
        final comparison = await imageService.getImageComparison(imageId);

        if (comparison is! Map) return;

        final comparisonData = Map<String, dynamic>.from(comparison);
        comparisons[productId] = comparisonData;

        final selectedImage = comparisonData['selected_image']?.toString();

        final selectedUrl = selectedImage == 'enhanced'
            ? comparisonData['enhanced_url']
            : comparisonData['original_url'];

        if (selectedUrl != null) {
          urls[productId] = selectedUrl.toString();
        }
      } catch (e) {
        debugPrint(
          'Could not load image comparison for product $productId: $e',
        );
      }
    }),
  );

  await loadArchivedProducts();

  updateCatalogState(
    drafts: result,
    draftImageUrls: urls,
    draftImagePaths: paths,
    draftImageIds: imageIds,
    draftImageComparisons: comparisons,
  );
}

Future<void> pickCatalogProductImage({
  required ImageService imageService,
  required void Function(XFile image, Uint8List bytes, String message)
  updateSelectedImage,
  required void Function(String message) updateMessage,
}) async {
  try {
    final image = await imageService.pickImage();

    if (image == null) return;

    final bytes = await imageService.readImageBytes(image);
    updateSelectedImage(
      image,
      bytes,
      'Image selected. Save the draft to upload it.',
    );
  } catch (e) {
    updateMessage('Could not select the image: $e');
  }
}

Future<void> uploadCatalogProductImage({
  required ImageService imageService,
  required XFile? selectedImage,
  required Uint8List? selectedImageBytes,
  required String productId,
  required TextEditingController titleController,
}) async {
  final image = selectedImage;
  final bytes = selectedImageBytes;

  if (image == null || bytes == null) {
    throw Exception('Please select a product image first.');
  }

  await imageService.replaceProductImage(
    productId: productId,
    image: image,
    bytes: bytes,
    title: titleController.text.trim(),
  );
}

Future<void> updateCatalogPublication({
  required CatalogService catalogService,
  required Future<void> Function(Future<void> Function() action) runAction,
  required Future<void> Function() loadDrafts,
  required void Function(String message) updateMessage,
  required String productId,
  required bool publish,
}) async {
  await runAction(() async {
    await catalogService.updatePublication(
      productId: productId,
      publish: publish,
    );

    updateMessage(
      publish
          ? 'Product published successfully.'
          : 'Product unpublished successfully.',
    );

    await loadDrafts();
  });
}

Future<void> requestCatalogImageEnhancement({
  required ImageService imageService,
  required Future<void> Function(Future<void> Function() action) runAction,
  required Future<void> Function() loadDrafts,
  required void Function(String message) updateMessage,
  required String storagePath,
}) async {
  if (storagePath.trim().isEmpty) {
    updateMessage('Upload a product image before enhancing it.');
    return;
  }

  await runAction(() async {
    await imageService.requestEnhancement(storagePath);

    updateMessage('Image enhanced successfully.');

    // Enhancement is already complete. Refreshing the product list
    // should not turn a successful enhancement into a failure message.
    try {
      await loadDrafts();
    } catch (e) {
      debugPrint('Image enhanced, but product refresh failed: $e');
    }
  });
}

Future<void> loadArchivedCatalogProducts({
  required CatalogService catalogService,
  required void Function(List<dynamic> archivedProducts) updateArchivedProducts,
  required void Function(String message) updateMessage,
}) async {
  try {
    final response = await catalogService.getArchivedProducts();
    updateArchivedProducts(response);
  } catch (e) {
    updateMessage('Unable to load archived products: $e');
  }
}

Future<void> republishArchivedCatalogProduct({
  required CatalogService catalogService,
  required Future<void> Function() loadDrafts,
  required void Function(bool loading, String message) updateLoadingState,
  required void Function(String message) updateMessage,
  required String productId,
}) async {
  updateLoadingState(true, '');

  try {
    await catalogService.republishArchivedProduct(productId);
    updateMessage('Product republished successfully.');
    await loadDrafts();
  } catch (e) {
    updateMessage('Unable to republish product: $e');
  } finally {
    updateLoadingState(false, '');
  }
}

void applyCatalogNavigation({
  required bool isEditing,
  required String? editingProductId,
  required String? savedProductId,
  required Map<String, dynamic>? generatedDraft,
  required TextEditingController inputController,
  required TextEditingController titleController,
  required TextEditingController descriptionController,
  required TextEditingController categoryController,
  required TextEditingController priceController,
  required void Function(bool isEditorMode) updateView,
  required void Function(String? value) setEditingProductId,
  required void Function(String? value) setSavedProductId,
  required void Function(Map<String, dynamic>? value) setGeneratedDraft,
  required void Function(XFile? value) setSelectedImage,
  required void Function(Uint8List? value) setSelectedImageBytes,
  required void Function(String message) updateMessage,
  required String messageText,
}) {
  if (isEditing) {
    updateView(true);
    return;
  }

  updateView(true);
  setEditingProductId(null);
  setSavedProductId(null);
  setGeneratedDraft(null);

  inputController.clear();
  titleController.clear();
  descriptionController.clear();
  categoryController.text = 'other';
  priceController.clear();

  setSelectedImage(null);
  setSelectedImageBytes(null);

  updateMessage(messageText);
}

void returnCatalogHome({
  required void Function() updateHomeView,
  required void Function(String message) updateMessage,
}) {
  updateHomeView();
  updateMessage('');
}

Future<void> deleteSavedCatalogProductImage({
  required CatalogService catalogService,
  required Future<void> Function(Future<void> Function() action) runAction,
  required Future<void> Function() loadDrafts,
  required void Function(String message) updateMessage,
  required void Function() clearEditorSavedImage,
  required String productId,
}) async {
  await runAction(() async {
    await catalogService.deleteProductImage(productId);
    clearEditorSavedImage();
    updateMessage('Product image deleted.');
    await loadDrafts();
  });
}
