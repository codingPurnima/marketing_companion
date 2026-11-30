import 'package:flutter/material.dart';

import '../models/voice_command_result.dart';
import '../services/speech_service.dart';
import '../services/voice_command_handler.dart';
import '../widgets/catalog/voice_command_confirmation_dialog.dart';

Future<void> processVoiceCommand({
  required BuildContext context,
  required TextEditingController voiceInputController,
  required VoiceCommandHandler voiceCommandHandler,
  required VoiceCommandResult interpretation,
  required SpeechService speechService,
  required Future<void> Function(Future<void> Function() action) runAction,
  required Future<void> Function() loadDrafts,
  required Future<void> Function() saveDraft,
  required Future<void> Function(Map<String, dynamic> product)
      startEditingProduct,
  required Future<void> Function(String productId, bool publish)
      updatePublication,
  required Future<void> Function(String productId) publishArchivedProduct,
  required bool mounted,
  required bool isEditorMode,
  required void Function(String message) updateMessage,
  required void Function(String? productId) updateVoiceMatchedProductId,
  required void Function() goHome,
  required Future<bool> Function(
    Map<String, dynamic> product,
    VoiceCommandUpdates updates,
  ) applyProductUpdates,
  required void Function(VoiceCommandUpdates updates) applyOpenDraftUpdates,
  required Future<void> Function(String catalogText) generateCatalogFromVoice,
  required Future<void> Function() suggestPriceByVoice,
  required Future<void> Function() enhanceImageByVoice,
  required Future<void> Function(Map<String, dynamic> product) shareProduct,
  required VoidCallback openProfile,
  required List<dynamic> Function() getDrafts,
  required List<dynamic> Function() getArchivedProducts,
  required void Function() openAddProduct,
}) async {
  final intent = interpretation.intent;

  if (intent == 'unknown') {
    final reply = interpretation.assistantReply ??
        'I could not understand that command. Please try again.';
    updateMessage(reply);
    await speechService.speak(reply);
    return;
  }

  voiceInputController.clear();

  if (intent == 'add_product') {
    openAddProduct();
    final reply = interpretation.assistantReply ??
        'Add Product is ready. Tell me about your product.';
    updateMessage(reply);
    await speechService.speak(reply);
    return;
  }

  if (intent == 'generate_catalog') {
    final text = interpretation.catalogText?.trim() ?? '';
    if (text.isEmpty) {
      const reply = 'Please describe the product you want to create.';
      updateMessage(reply);
      await speechService.speak(reply);
      return;
    }
    await generateCatalogFromVoice(text);
    return;
  }

  if (intent == 'open_profile') {
    openProfile();
    if (interpretation.assistantReply != null) {
      await speechService.speak(interpretation.assistantReply!);
    }
    return;
  }

  if (intent == 'go_home') {
    goHome();
    if (interpretation.assistantReply != null) {
      await speechService.speak(interpretation.assistantReply!);
    }
    return;
  }

  if (intent == 'suggest_price') {
    await suggestPriceByVoice();
    return;
  }

  if (intent == 'enhance_image') {
    if (!isEditorMode) {
      const reply = 'Open a product in the editor first to enhance its image.';
      updateMessage(reply);
      await speechService.speak(reply);
      return;
    }
    await enhanceImageByVoice();
    return;
  }

  if (intent == 'list_products') {
    await runAction(loadDrafts);
    if (!mounted) return;

    final currentDrafts = getDrafts();
    final response = currentDrafts.isEmpty
        ? 'You have no products in your catalog yet.'
        : 'You have ${currentDrafts.length} products in your catalog.';

    updateMessage(response);
    await speechService.speak(response);
    return;
  }

  if (intent == 'save_draft') {
    if (!isEditorMode) {
      const reply = 'Please open Add Product or Edit Product before saving.';
      updateMessage(reply);
      await speechService.speak(reply);
      return;
    }

    await saveDraft();
    if (!mounted) return;
    await speechService.speak(interpretation.assistantReply ?? 'Draft saved.');
    return;
  }

  if (intent == 'load_archived_products') {
    goHome();
    await runAction(loadDrafts);
    if (!mounted) return;

    final count = getArchivedProducts().length;
    final response = count == 0
        ? 'You have no archived products.'
        : 'You have $count archived products on your home screen.';

    updateMessage(response);
    await speechService.speak(response);
    return;
  }

  // Handle direct voice edits to the currently open draft in the editor
  if (intent == 'edit_product' &&
      isEditorMode &&
      (interpretation.productQuery == null ||
          interpretation.productQuery!.trim().isEmpty) &&
      interpretation.updates != null) {
    applyOpenDraftUpdates(interpretation.updates!);
    final reply =
        interpretation.assistantReply ?? 'Updated the draft fields.';
    updateMessage(reply);
    await speechService.speak(reply);
    return;
  }

  final productName = interpretation.productQuery?.trim() ?? '';
  if (productName.isEmpty) {
    const reply = 'Which product do you mean?';
    updateMessage(reply);
    await speechService.speak(reply);
    return;
  }

  await runAction(loadDrafts);
  if (!mounted) return;

  final matches = voiceCommandHandler.findMatches(
    productName: productName,
    intent: intent,
    drafts: getDrafts(),
    archivedProducts: getArchivedProducts(),
  );

  if (matches.isEmpty) {
    final reply = 'I could not find a product matching $productName.';
    updateMessage(reply);
    await speechService.speak(reply);
    return;
  }

  if (voiceCommandHandler.hasAmbiguousMatches(matches)) {
    final names = matches.take(3).map((p) => p['title'].toString()).join(', ');
    final reply =
        'Multiple products match: $names. Please specify which one you mean.';
    updateMessage(reply);
    await speechService.speak(reply);
    return;
  }

  final product = matches.first;
  final productId = product['id'].toString();
  final title = product['title']?.toString() ?? 'this product';
  final status = product['status']?.toString();

  if (intent == 'find_product') {
    goHome();
    updateVoiceMatchedProductId(productId);
    final reply = interpretation.assistantReply ?? 'I found $title.';
    updateMessage(reply);
    await speechService.speak(reply);
    return;
  }

  if (intent == 'share_product') {
    if (!voiceCommandHandler.canExecute(intent: intent, status: status)) {
      final reply = 'Publish $title before sharing it.';
      updateMessage(reply);
      await speechService.speak(reply);
      return;
    }
    await shareProduct(product);
    return;
  }

  if (intent == 'edit_product') {
    final updates = interpretation.updates;
    final hasUpdates = updates != null &&
        (updates.title != null ||
            updates.description != null ||
            updates.category != null ||
            updates.price != null ||
            updates.materialsCostInr != null ||
            updates.laborHours != null ||
            updates.laborRateInrPerHr != null ||
            updates.packagingCostInr != null ||
            updates.overheadCostInr != null);

    if (hasUpdates) {
      final success = await applyProductUpdates(product, updates);
      if (!mounted) return;
      if (success) {
        updateVoiceMatchedProductId(productId);
        final reply = '$title has been updated successfully.';
        updateMessage(reply);
        await speechService.speak(reply);
      } else {
        await speechService.speak(
          'I could not update $title. Please check the details.',
        );
      }
      return;
    }

    await startEditingProduct(product);
    updateVoiceMatchedProductId(productId);
    final reply = 'Loaded $title for editing.';
    updateMessage(reply);
    await speechService.speak(reply);
    return;
  }

  if (!voiceCommandHandler.canExecute(intent: intent, status: status)) {
    final response = switch (intent) {
      'publish_product' =>
        '$title is not a draft. Only drafts can be published.',
      'archive_product' => '$title is not currently published.',
      'republish_product' => '$title is not archived.',
      _ => 'This action cannot be performed on $title.',
    };
    updateMessage(response);
    await speechService.speak(response);
    return;
  }

  final publish = intent == 'publish_product' || intent == 'republish_product';

  final confirmed = await VoiceCommandConfirmationDialog.show(
    context: context,
    title: title,
    publish: publish,
    speechService: speechService,
  );

  if (!mounted) return;

  if (confirmed != true) {
    updateMessage('Action cancelled.');
    await speechService.speak('Action cancelled.');
    return;
  }

  try {
    if (intent == 'republish_product') {
      await publishArchivedProduct(productId);
    } else {
      await updatePublication(productId, publish);
      await loadDrafts();
    }

    if (!mounted) return;

    final response = intent == 'republish_product'
        ? '$title has been republished successfully.'
        : publish
            ? '$title has been published successfully.'
            : '$title has been archived successfully.';

    updateVoiceMatchedProductId(productId);
    updateMessage(response);
    await speechService.speak(response);
  } catch (e) {
    if (!mounted) return;
    updateMessage('Could not complete the action: $e');
    await speechService.speak('Sorry, the action could not be completed.');
  }
}

Future<void> manageVoiceListening({
  required bool speechAvailable,
  required bool loading,
  required bool isListening,
  required TextEditingController voiceInputController,
  required Future<void> Function({
    required void Function(String recognizedWords) onResult,
    VoidCallback? onSpeechFinished,
  }) startListening,
  required Future<void> Function() onStop,
  required void Function(void Function()) updateState,
}) async {
  if (!speechAvailable || loading || isListening) return;

  voiceInputController.clear();

  await startListening(
    onResult: (recognizedWords) {
      updateState(() {
        voiceInputController.text = recognizedWords;
        voiceInputController.selection = TextSelection.collapsed(
          offset: voiceInputController.text.length,
        );
      });
    },
    onSpeechFinished: () {
      if (voiceInputController.text.trim().isNotEmpty) {
        onStop();
      }
    },
  );
}

Future<void> stopVoiceListening({
  required Future<void> Function() stopListening,
  required Future<void> Function() onSubmit,
}) async {
  await stopListening();
  await onSubmit();
}