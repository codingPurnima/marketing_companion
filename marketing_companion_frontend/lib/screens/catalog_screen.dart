import 'dart:async';
import 'dart:typed_data';
import 'package:marketing_companion_frontend/widgets/dialogs/sign_out_dialog.dart';

import '../utils/catalog_actions.dart';

import '../services/api_service.dart';
import 'package:flutter/material.dart';

import '../config/app_config.dart';
import 'profile_screen.dart';

import 'package:share_plus/share_plus.dart';

import '../services/image_service.dart';
import '../services/speech_service.dart';
import '../widgets/catalog/catalog_generation_section.dart';
import '../widgets/catalog/product_editor_section.dart';
import '../services/catalog_service.dart';
import '../services/voice_command_handler.dart';
import '../controllers/voice_assistant_controller.dart';
import '../widgets/catalog/voice_assistant_section.dart';
import '../models/voice_command_result.dart';
import '../services/voice_understanding_service.dart';
import '../providers/locale_provider.dart';
import '../../l10n/ui_text.dart';
import '../utils/handle_voice_cmds.dart';

import 'home_screen.dart';

enum CatalogView { home, editor }

class CatalogScreen extends StatefulWidget {
  final VoiceAssistantController voiceAssistantController;
  final LocaleController localeController;

  const CatalogScreen({
    super.key,
    required this.voiceAssistantController,
    required this.localeController,
  });

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  final inputController = TextEditingController();
  final titleController = TextEditingController();
  final descriptionController = TextEditingController();
  final categoryController = TextEditingController(text: 'other');
  final priceController = TextEditingController();
  final voiceInputController = TextEditingController(); // Voice commands

  Map<String, String> draftImagePaths = {};

  late final ApiService apiService;
  late final ImageService imageService;
  SpeechService get speechService =>
      widget.voiceAssistantController.speechService;
  late final VoiceCommandHandler voiceCommandHandler;
  late final CatalogService catalogService;
  late final VoiceUnderstandingService voiceUnderstandingService;

  XFile? selectedImage;
  Uint8List? selectedImageBytes;

  String? savedProductId;
  Map<String, String> draftImageUrls = {};

  Map<String, String> draftImageIds = {};
  Map<String, Map<String, dynamic>> draftImageComparisons = {};

  Map<String, dynamic>? generatedDraft;
  List<dynamic> drafts = [];

  bool loading = false;
  String message = '';

  bool initialProductsLoading = true;
  String? initialProductsError;
  bool _hasLoadedProducts = false;

  String? editingProductId;

  List<dynamic> archivedProducts = [];

  String? voiceMatchedProductId;

  bool get speechAvailable => widget.voiceAssistantController.speechAvailable;

  bool get isListening => widget.voiceAssistantController.isListening;

  String get speechMessage => widget.voiceAssistantController.speechMessage;

  CatalogView currentView = CatalogView.home;

  final ScrollController homeScrollController = ScrollController();
  final Map<String, GlobalKey> productItemKeys = {};

  final materialsCostController = TextEditingController();
  final laborHoursController = TextEditingController();
  final laborRateController = TextEditingController();
  final packagingCostController = TextEditingController();
  final overheadCostController = TextEditingController();

  Map<String, dynamic>? priceSuggestion;
  bool suggestingPrice = false;

  Future<void> scrollToVoiceMatchedProduct() async {
    final productId = voiceMatchedProductId;
    if (productId == null || !mounted) return;

    final key = productItemKeys[productId];
    final targetContext = key?.currentContext;

    if (targetContext == null) return;

    await Scrollable.ensureVisible(
      targetContext,
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeInOutCubic,
      alignment: 0.25,
    );

    if (!mounted || voiceMatchedProductId != productId) return;

    await Future.delayed(const Duration(milliseconds: 10));

    if (!mounted || voiceMatchedProductId != productId) return;

    setState(() {
      voiceMatchedProductId = null;
    });
  }

  void startEditingProduct(Map<String, dynamic> product) {
    setState(() {
      currentView = CatalogView.editor;
      editingProductId = product['id'].toString();

      titleController.text = product['title']?.toString() ?? '';
      descriptionController.text = product['description']?.toString() ?? '';
      categoryController.text = product['category']?.toString() ?? '';
      priceController.text = product['price']?.toString() ?? '';

      _clearInvestmentAndSuggestionState();

      selectedImage = null;
      selectedImageBytes = null;

      message = UiText.get(context, 'editingMessage');
    });

    // Optional: fetch a live market price benchmark for the existing product.
    recalculatePriceSuggestion();
  }

  Future<void> selectImage(String productId, String selection) async {
    final imageId = draftImageIds[productId];

    if (imageId == null) {
      throw Exception('Image record not found.');
    }

    await runAction(() async {
      final result = await imageService.selectImage(
        imageId: imageId,
        selection: selection,
      );

      message = result is Map
          ? result['message']?.toString() ?? 'Image selection updated.'
          : 'Image selection updated.';

      await loadDrafts();
    });
  }

  void _showFeedback(String text) {
    if (!mounted || text.trim().isEmpty) return;

    final overlay = Overlay.of(context);

    late OverlayEntry entry;

    entry = OverlayEntry(
      builder: (context) => Positioned(
        top: MediaQuery.of(context).padding.top + kToolbarHeight + 8,
        left: 16,
        right: 16,
        child: Material(
          elevation: 6,
          borderRadius: BorderRadius.circular(12),
          color: Theme.of(context).colorScheme.inverseSurface,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text(
              text,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onInverseSurface,
              ),
            ),
          ),
        ),
      ),
    );

    overlay.insert(entry);

    Future.delayed(const Duration(seconds: 3), () {
      entry.remove();
      entry.dispose();
    });
  }

  Future<void> runAction(Future<void> Function() action) async {
    if (!mounted) return;

    setState(() {
      loading = true;
      message = '';
    });

    try {
      await action();
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      _showFeedback(msg);
      await speechService.speakError(
        e,
        isHindi: widget.localeController.locale.languageCode == 'hi',
      );
    } finally {
      if (mounted) {
        setState(() => loading = false);
      }
    }
  }

  Future<void> generateCatalog() async {
    await generateCatalogDraft(
      catalogService: catalogService,
      inputController: inputController,
      titleController: titleController,
      descriptionController: descriptionController,
      categoryController: categoryController,
      priceController: priceController,
      runAction: runAction,
      speechService: speechService,
      updateGeneratedDraft: (draft) {
        if (!mounted) return;
        setState(() {
          generatedDraft = draft;
          if (draft != null) {
            _populateInvestmentsFromDraft(draft);
          }
        });
      },
      updateMessage: _showFeedback,
    );
  }

  Future<void> pickProductImage() async {
    await pickCatalogProductImage(
      imageService: imageService,
      updateSelectedImage: (image, bytes, messageText) {
        if (!mounted) return;
        setState(() {
          selectedImage = image;
          selectedImageBytes = bytes;
          message = messageText;
        });
      },
      updateMessage: (messageText) {
        if (!mounted) return;
        setState(() => message = messageText);
      },
    );
  }

  Future<void> uploadProductImage(String productId) async {
    await uploadCatalogProductImage(
      imageService: imageService,
      selectedImage: selectedImage,
      selectedImageBytes: selectedImageBytes,
      productId: productId,
      titleController: titleController,
    );
  }

  Future<void> saveDraft() async {
    await saveCatalogDraft(
      catalogService: catalogService,
      imageService: imageService,
      inputController: inputController,
      titleController: titleController,
      descriptionController: descriptionController,
      categoryController: categoryController,
      priceController: priceController,
      runAction: runAction,
      loadDrafts: loadDrafts,
      updateMessage: (messageText) {
        if (!mounted) return;
        setState(() => message = messageText);
      },
      updateState: (updater) {
        if (!mounted) return;
        setState(updater);
      },
      onProductUpdated: () {
        if (!mounted) return;
        currentView = CatalogView.home;
      },
      uploadProductImage: uploadProductImage,
      editingProductId: editingProductId,
      savedProductId: savedProductId,
      selectedImage: selectedImage,
      selectedImageBytes: selectedImageBytes,
      generatedDraft: generatedDraft,
      setSavedProductId: (value) => savedProductId = value,
      setEditingProductId: (value) => editingProductId = value,
      setSelectedImage: (value) => selectedImage = value,
      setSelectedImageBytes: (value) => selectedImageBytes = value,
      setGeneratedDraft: (value) => generatedDraft = value,
    );
  }

  Future<void> loadDrafts() async {
    if (!_hasLoadedProducts && mounted) {
      setState(() {
        initialProductsLoading = true;
        initialProductsError = null;
      });
    }
    try {
      await loadCatalogDrafts(
        catalogService: catalogService,
        imageService: imageService,
        loadArchivedProducts: loadArchivedProducts,
        updateCatalogState:
            ({
              required List<dynamic> drafts,
              required Map<String, String> draftImageUrls,
              required Map<String, String> draftImagePaths,
              required Map<String, String> draftImageIds,
              required Map<String, Map<String, dynamic>> draftImageComparisons,
            }) {
              if (!mounted) return;

              setState(() {
                this.drafts = drafts;
                this.draftImageUrls = draftImageUrls;
                this.draftImagePaths = draftImagePaths;
                this.draftImageIds = draftImageIds;
                this.draftImageComparisons = draftImageComparisons;
                initialProductsError = null;
                _hasLoadedProducts = true;
              });

              if (voiceMatchedProductId != null) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) return;
                  scrollToVoiceMatchedProduct();
                });
              }
            },
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          initialProductsError = e.toString().replaceFirst('Exception: ', '');
        });
      }
      rethrow;
    } finally {
      if (mounted && initialProductsLoading) {
        setState(() => initialProductsLoading = false);
      }
    }
  }

  Future<void> updatePublication(String productId, bool publish) async {
    if (!mounted) return;

    setState(() {
      loading = true;
      message = '';
    });

    try {
      // Let API errors propagate to processVoiceCommand().
      await catalogService.updatePublication(
        productId: productId,
        publish: publish,
      );

      // Refresh separately: a refresh failure should not undo
      // the fact that the publication request succeeded.
      try {
        await loadDrafts();
      } catch (e) {
        debugPrint('Products refreshed unsuccessfully: $e');
      }
    } finally {
      if (mounted) {
        setState(() => loading = false);
      }
    }
  }

  Future<void> testEditorImageEnhancement() async {
    if (loading) return;

    await runAction(() async {
      String? storagePath;
      var productId = editingProductId;

      // Create a draft if this is a new product.
      if (productId == null) {
        final title = titleController.text.trim();
        final description = descriptionController.text.trim();
        final category = categoryController.text.trim();
        final priceText = priceController.text.trim();

        if (title.isEmpty || description.isEmpty) {
          throw Exception('Enter the product title and description first.');
        }

        if (selectedImage == null || selectedImageBytes == null) {
          throw Exception('Choose a product image first.');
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
          throw Exception('Choose a valid product category.');
        }

        final price = priceText.isEmpty ? null : double.tryParse(priceText);

        if (priceText.isNotEmpty && (price == null || price < 0)) {
          throw Exception('Enter a valid price.');
        }

        final result = await catalogService.createDraft(
          title: title,
          description: description,
          category: category,
          materials: generatedDraft?['materials'] ?? [],
          tags: generatedDraft?['tags'] ?? [],
          price: price,
        );

        if (result is! Map || result['id'] == null) {
          throw Exception('Could not create the product draft.');
        }

        productId = result['id'].toString();

        // Preserve the draft ID even if the subsequent upload fails.
        setState(() {
          editingProductId = productId;
        });
      }

      // Upload a newly selected image.
      if (selectedImage != null && selectedImageBytes != null) {
        storagePath = await imageService.uploadProductImage(
          productId: productId,
          image: selectedImage!,
          bytes: selectedImageBytes!,
          title: titleController.text.trim(),
        );

        setState(() {
          selectedImage = null;
          selectedImageBytes = null;
        });

        // Refresh image records so a retry can find the uploaded image.
        await loadDrafts();
      } else {
        // Reuse the image already uploaded for this product.
        storagePath = draftImagePaths[productId];
      }

      if (storagePath == null || storagePath.trim().isEmpty) {
        throw Exception('No uploaded product image was found.');
      }

      // ImageService validates that enhancement actually completed.
      await imageService.requestEnhancement(storagePath);

      // Refresh the comparison and selected image information.
      await loadDrafts();

      _showFeedback('Image enhanced successfully.');
    });
  }

  Future<void> signOut() async {
    await supabase.auth.signOut();
  }

  Future<void> loadArchivedProducts() async {
    await loadArchivedCatalogProducts(
      catalogService: catalogService,
      updateArchivedProducts: (response) {
        if (!mounted) return;
        setState(() => archivedProducts = response);
      },
      updateMessage: (messageText) {
        if (!mounted) return;
        setState(() => message = messageText);
      },
    );
  }

  Future<void> publishArchivedProduct(String productId) async {
    await republishArchivedCatalogProduct(
      catalogService: catalogService,
      loadDrafts: loadDrafts,
      updateLoadingState: (loadingState, messageText) {
        if (!mounted) return;
        setState(() {
          loading = loadingState;
          message = messageText;
        });
      },
      updateMessage: (messageText) {
        if (!mounted) return;
        setState(() => message = messageText);
      },
      productId: productId,
    );
  }

  Future<void> republishArchivedProductForVoice(String productId) async {
    if (!mounted) return;

    setState(() {
      loading = true;
      message = '';
    });

    try {
      // Let API errors propagate to processVoiceCommand().
      await catalogService.republishArchivedProduct(productId);

      try {
        await loadDrafts();
      } catch (e) {
        debugPrint('Products refreshed unsuccessfully: $e');
      }
    } finally {
      if (mounted) {
        setState(() => loading = false);
      }
    }
  }

  Map<String, dynamic> _collectInvestmentsPayload() {
    double parseOrZero(TextEditingController c) =>
        double.tryParse(c.text.trim()) ?? 0.0;

    final rateText = laborRateController.text.trim();
    final parsedRate = rateText.isEmpty ? null : double.tryParse(rateText);

    return {
      'materials_cost_inr': parseOrZero(materialsCostController),
      'labor_hours': parseOrZero(laborHoursController),
      'labor_rate_inr_per_hr': parsedRate,
      'packaging_cost_inr': parseOrZero(packagingCostController),
      'overhead_cost_inr': parseOrZero(overheadCostController),
      'desired_margin_pct': 25.0,
    };
  }

  void _populateInvestmentsFromDraft(Map<String, dynamic> draft) {
    final inv = draft['investments'];
    if (inv is Map) {
      String numText(dynamic v) => (v is num && v > 0) ? v.toString() : '';

      materialsCostController.text = numText(inv['materials_cost_inr']);
      laborHoursController.text = numText(inv['labor_hours']);
      laborRateController.text = numText(inv['labor_rate_inr_per_hr']);
      packagingCostController.text = numText(inv['packaging_cost_inr']);
      overheadCostController.text = numText(inv['overhead_cost_inr']);
    }

    final suggestion = draft['price_suggestion'];
    priceSuggestion = suggestion is Map
        ? Map<String, dynamic>.from(suggestion)
        : null;
  }

  void _clearInvestmentAndSuggestionState() {
    materialsCostController.clear();
    laborHoursController.clear();
    laborRateController.clear();
    packagingCostController.clear();
    overheadCostController.clear();
    priceSuggestion = null;
  }

  Future<void> recalculatePriceSuggestion() async {
    if (suggestingPrice || loading) return;

    final title = titleController.text.trim();
    if (title.isEmpty) {
      _showFeedback('Enter a product title first to suggest a price.');
      return;
    }

    setState(() => suggestingPrice = true);
    try {
      final result = await catalogService.suggestPrice(
        title: title,
        description: descriptionController.text.trim(),
        category: categoryController.text.trim().isEmpty
            ? 'other'
            : categoryController.text.trim(),
        materials: List<dynamic>.from(generatedDraft?['materials'] ?? []),
        investments: _collectInvestmentsPayload(),
      );

      if (!mounted) return;
      if (result is Map) {
        setState(() {
          priceSuggestion = Map<String, dynamic>.from(result);
        });
      }
    } catch (e) {
      _showFeedback(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) {
        setState(() => suggestingPrice = false);
      }
    }
  }

  void applySuggestedPrice() {
    final suggested = priceSuggestion?['suggested_price_inr'];
    if (suggested == null) return;

    setState(() {
      priceController.text = suggested.toString();
      priceController.selection = TextSelection.collapsed(
        offset: priceController.text.length,
      );
    });
    _showFeedback('Applied suggested price ₹$suggested.');
  }

  @override
  void initState() {
    super.initState();
    apiService = ApiService(baseUrl: apiBaseUrl, supabaseClient: supabase);
    catalogService = CatalogService(apiService: apiService);
    imageService = ImageService(
      supabaseClient: supabase,
      apiService: apiService,
    );
    voiceUnderstandingService = VoiceUnderstandingService(
      apiService: apiService,
    );
    voiceCommandHandler = VoiceCommandHandler();
    widget.voiceAssistantController.addListener(_handleVoiceAssistantChanged);

    widget.voiceAssistantController.initialize();

    loadDrafts().catchError((_) {});
  }

  void _handleVoiceAssistantChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<bool> applyVoiceProductUpdates(
    Map<String, dynamic> product,
    VoiceCommandUpdates updates,
  ) async {
    // Load the existing product values into the editor first.
    startEditingProduct(product);

    if (updates.title != null) {
      titleController.text = updates.title!;
    }

    if (updates.description != null) {
      descriptionController.text = updates.description!;
    }

    if (updates.category != null) {
      categoryController.text = updates.category!;
    }

    if (updates.price != null) {
      priceController.text = updates.price!.toString();
    }

    if (updates.materialsCostInr != null) {
      materialsCostController.text = updates.materialsCostInr!.toString();
    }

    if (updates.laborHours != null) {
      laborHoursController.text = updates.laborHours!.toString();
    }

    if (updates.laborRateInrPerHr != null) {
      laborRateController.text = updates.laborRateInrPerHr!.toString();
    }

    if (updates.packagingCostInr != null) {
      packagingCostController.text = updates.packagingCostInr!.toString();
    }

    if (updates.overheadCostInr != null) {
      overheadCostController.text = updates.overheadCostInr!.toString();
    }

    // Save through the existing catalog workflow.
    await saveDraft();

    // saveCatalogDraft clears editingProductId only after a successful update.
    final success =
        editingProductId == null && message == 'Product updated successfully.';

    if (success && mounted) {
      setState(() {
        currentView = CatalogView.home;
      });
    }

    return success;
  }

  void applyOpenDraftUpdates(VoiceCommandUpdates updates) {
    setState(() {
      if (updates.title != null) titleController.text = updates.title!;
      if (updates.description != null) {
        descriptionController.text = updates.description!;
      }
      if (updates.category != null) categoryController.text = updates.category!;
      if (updates.price != null)
        priceController.text = updates.price!.toString();
      if (updates.materialsCostInr != null) {
        materialsCostController.text = updates.materialsCostInr!.toString();
      }
      if (updates.laborHours != null) {
        laborHoursController.text = updates.laborHours!.toString();
      }
      if (updates.laborRateInrPerHr != null) {
        laborRateController.text = updates.laborRateInrPerHr!.toString();
      }
      if (updates.packagingCostInr != null) {
        packagingCostController.text = updates.packagingCostInr!.toString();
      }
      if (updates.overheadCostInr != null) {
        overheadCostController.text = updates.overheadCostInr!.toString();
      }
    });
  }

  Future<void> startListening() async {
    await manageVoiceListening(
      speechAvailable: speechAvailable,
      loading: loading,
      isListening: isListening,
      voiceInputController: voiceInputController,
      startListening:
          ({
            required void Function(String recognizedWords) onResult,
            VoidCallback? onSpeechFinished,
          }) => widget.voiceAssistantController.startListening(
            onResult: onResult,
            onSpeechFinished: onSpeechFinished,
          ),
      onStop: handleVoiceCommand,
      updateState: (fn) {
        if (!mounted) return;
        setState(fn);
      },
    );
  }

  Future<void> stopListening() async {
    await stopVoiceListening(
      stopListening: () => widget.voiceAssistantController.stopListening(),
      onSubmit: handleVoiceCommand,
    );
  }

  Future<void> shareProduct(Map<String, dynamic> product) async {
    final productId = product['id']?.toString();

    if (productId == null || productId.isEmpty) return;

    if (product['status'] != 'published') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Publish this product before sharing it.'),
        ),
      );
      return;
    }

    final productUrl = Uri.https(
      'marketing-companion.pages.dev',
      '/',
      {'product': productId},
    ).toString();

    final title = product['title']?.toString() ?? 'this product';

    await SharePlus.instance.share(
      ShareParams(text: 'Check out my handmade product: $title\n$productUrl'),
    );
  }

  void openAddProduct() {
    setState(() {
      _clearInvestmentAndSuggestionState();
    });

    applyCatalogNavigation(
      isEditing: false,
      editingProductId: editingProductId,
      savedProductId: savedProductId,
      generatedDraft: generatedDraft,
      inputController: inputController,
      titleController: titleController,
      descriptionController: descriptionController,
      categoryController: categoryController,
      priceController: priceController,
      updateView: (isEditorMode) {
        if (!mounted) return;
        setState(
          () => currentView = isEditorMode
              ? CatalogView.editor
              : CatalogView.home,
        );
      },
      setEditingProductId: (value) => editingProductId = value,
      setSavedProductId: (value) => savedProductId = value,
      setGeneratedDraft: (value) => generatedDraft = value,
      setSelectedImage: (value) => selectedImage = value,
      setSelectedImageBytes: (value) => selectedImageBytes = value,
      updateMessage: (messageText) {
        if (!mounted) return;
        setState(() => message = messageText);
      },
      messageText: '',
    );
  }

  void openProductEditor(Map<String, dynamic> product) {
    startEditingProduct(product);

    applyCatalogNavigation(
      isEditing: true,
      editingProductId: editingProductId,
      savedProductId: savedProductId,
      generatedDraft: generatedDraft,
      inputController: inputController,
      titleController: titleController,
      descriptionController: descriptionController,
      categoryController: categoryController,
      priceController: priceController,
      updateView: (isEditorMode) {
        if (!mounted) return;
        setState(
          () => currentView = isEditorMode
              ? CatalogView.editor
              : CatalogView.home,
        );
      },
      setEditingProductId: (value) => editingProductId = value,
      setSavedProductId: (value) => savedProductId = value,
      setGeneratedDraft: (value) => generatedDraft = value,
      setSelectedImage: (value) => selectedImage = value,
      setSelectedImageBytes: (value) => selectedImageBytes = value,
      updateMessage: (messageText) {
        if (!mounted) return;
        setState(() => message = messageText);
      },
      messageText: UiText.get(context, 'editingMessage'),
    );
  }

  void returnHome() {
    returnCatalogHome(
      updateHomeView: () {
        if (!mounted) return;
        setState(() {
          currentView = CatalogView.home;
        });
      },
      updateMessage: (messageText) {
        if (!mounted) return;
        setState(() => message = messageText);
      },
    );
  }

  Future<void> startCatalogListening() async {
    if (!speechAvailable || loading || isListening) return;

    inputController.clear();

    await speechService.startListening(
      onResult: (recognizedWords) {
        if (!mounted) return;

        setState(() {
          inputController.text = recognizedWords;
          inputController.selection = TextSelection.collapsed(
            offset: inputController.text.length,
          );
        });
      },
    );
  }

  Future<void> stopCatalogListening() async {
    await speechService.stopListening();
  }

  Future<void> handleVoiceCommand() async {
    final transcript = voiceInputController.text.trim();
    if (transcript.isEmpty || loading) return;

    VoiceCommandResult interpretation;

    setState(() {
      loading = true;
      message = '';
    });

    try {
      interpretation = await voiceUnderstandingService.understandCommand(
        transcript: transcript,
        languageHint: widget.localeController.locale.languageCode == 'hi'
            ? 'hi-IN'
            : 'en-IN',
        contextProductTitle: getVoiceContextProductTitle(),
        isEditorOpen: currentView == CatalogView.editor,
      );
    } catch (e) {
      if (mounted) {
        final friendlyText = e.toString().replaceFirst('Exception: ', '');
        _showFeedback(friendlyText);
        await speechService.speakError(
          e,
          isHindi: widget.localeController.locale.languageCode == 'hi',
        );
      }
      return;
    } finally {
      if (mounted) {
        setState(() => loading = false);
      }
    }

    if (interpretation.needsClarification) {
      final question =
          interpretation.clarificationQuestion ??
          UiText.get(context, 'clarifyCommand');
      _showFeedback(question);
      await speechService.speak(question);
      return;
    }

    await processVoiceCommand(
      context: context,
      voiceInputController: voiceInputController,
      voiceCommandHandler: voiceCommandHandler,
      interpretation: interpretation,
      speechService: speechService,
      runAction: runAction,
      loadDrafts: loadDrafts,
      saveDraft: saveDraft,
      startEditingProduct: (product) async => startEditingProduct(product),
      updatePublication: updatePublication,
      publishArchivedProduct: republishArchivedProductForVoice,
      mounted: mounted,
      isEditorMode: currentView == CatalogView.editor,
      updateMessage: _showFeedback,
      updateVoiceMatchedProductId: (productId) {
        if (!mounted) return;
        setState(() => voiceMatchedProductId = productId);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) scrollToVoiceMatchedProduct();
        });
      },
      goHome: () {
        if (!mounted) return;
        setState(() {
          currentView = CatalogView.home;
          message = '';
        });
      },
      applyProductUpdates: applyVoiceProductUpdates,
      applyOpenDraftUpdates: applyOpenDraftUpdates,
      generateCatalogFromVoice: (catalogText) async {
        if (currentView != CatalogView.editor) {
          openAddProduct();
        }
        inputController.text = catalogText;
        await generateCatalog();
      },
      suggestPriceByVoice: () async {
        await recalculatePriceSuggestion();
        final suggested = priceSuggestion?['suggested_price_inr'];
        final rationale = priceSuggestion?['rationale']?.toString() ?? '';
        if (suggested != null) {
          await speechService.speak(
            'Suggested price is $suggested rupees. $rationale',
          );
        }
      },
      enhanceImageByVoice: testEditorImageEnhancement,
      shareProduct: shareProduct,
      openProfile: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) =>
                ProfileScreen(localeController: widget.localeController),
          ),
        );
      },
      getDrafts: () => drafts,
      getArchivedProducts: () => archivedProducts,
      openAddProduct: openAddProduct,
    );
  }

  String? getVoiceContextProductTitle() {
    final productId = voiceMatchedProductId;

    if (productId == null) return null;

    final allProducts = [...drafts, ...archivedProducts];

    for (final item in allProducts) {
      if (item is! Map) continue;

      if (item['id']?.toString() == productId) {
        return item['title']?.toString();
      }
    }

    return null;
  }

  Future<bool?> showSignOutDialog(BuildContext context) {
    return showDialog<bool>(
      context: context,
      builder: (_) => SignOutDialog(speechService: speechService),
    );
  }

  Future<void> _handleSignOut() async {
    final shouldSignOut = await showSignOutDialog(context);

    if (shouldSignOut == true && mounted) {
      await signOut();
    }
  }

Future<void> selectEditorImage(String selection) async {
  final productId = editingProductId;

  if (productId == null) return;

  final imageId = draftImageIds[productId];

  if (imageId == null) {
    _showFeedback('Could not find the product image record.');
    return;
  }

  final comparison = draftImageComparisons[productId];

  if (selection == 'enhanced' &&
      comparison?['enhanced_url'] == null) {
    _showFeedback('Enhance the image before selecting this version.');
    return;
  }

  await runAction(() async {
    await imageService.selectImage(
      imageId: imageId,
      selection: selection,
    );

    if (!mounted) return;

    final updatedComparison = Map<String, dynamic>.from(
      comparison ?? {},
    );

    updatedComparison['selected_image'] = selection;

    final selectedUrl = selection == 'enhanced'
        ? updatedComparison['enhanced_url']
        : updatedComparison['original_url'];

    setState(() {
      draftImageComparisons[productId] = updatedComparison;

      if (selectedUrl != null) {
        draftImageUrls[productId] = selectedUrl.toString();
      }
    });

    _showFeedback(
      selection == 'enhanced'
          ? UiText.get(context, 'enhancedSelected')
          : UiText.get(context, 'ori'),
    );
  });
}


  Future<void> deleteSavedImage() async {
    final productId = editingProductId;
    if (productId == null || loading) return;

    final isHindi = UiText.isHindi(context);
    final confirmTitle = isHindi ? 'फोटो हटाएं?' : 'Delete image?';
    final confirmBody = isHindi
        ? 'क्या आप वाकई इस उत्पाद की मौजूदा फोटो हटाना चाहते हैं?'
        : 'Are you sure you want to delete this product\'s saved image?';

    unawaited(speechService.speak('$confirmTitle $confirmBody'));

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(confirmTitle),
        content: Text(confirmBody),
        actions: [
          TextButton(
            onPressed: () {
              unawaited(speechService.stopSpeaking());
              Navigator.pop(dialogContext, false);
            },
            child: Text(UiText.get(context, 'cancel')),
          ),
          FilledButton(
            onPressed: () {
              unawaited(speechService.stopSpeaking());
              Navigator.pop(dialogContext, true);
            },
            child: Text(UiText.get(context, 'removeImage')),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    await deleteSavedCatalogProductImage(
      catalogService: catalogService,
      runAction: runAction,
      loadDrafts: loadDrafts,
      updateMessage: _showFeedback,
      productId: productId,
      clearEditorSavedImage: () {
        if (!mounted) return;
        setState(() {
          draftImageComparisons.remove(productId);
          draftImageUrls.remove(productId);
          draftImagePaths.remove(productId);
          draftImageIds.remove(productId);
          selectedImage = null;
          selectedImageBytes = null;
        });
      },
    );
  }

  @override
  void dispose() {
    inputController.dispose();
    titleController.dispose();
    descriptionController.dispose();
    categoryController.dispose();
    priceController.dispose();
    materialsCostController.dispose();
    laborHoursController.dispose();
    laborRateController.dispose();
    packagingCostController.dispose();
    overheadCostController.dispose();
    widget.voiceAssistantController.removeListener(
      _handleVoiceAssistantChanged,
    );
    selectedImageBytes = null;
    voiceInputController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (currentView == CatalogView.home) {
      return HomeScreen(
        products: drafts,
        imageUrls: draftImageUrls,
        loading: loading,
        message: message,
        voiceInputController: voiceInputController,
        speechAvailable: speechAvailable,
        isListening: isListening,
        speechMessage: speechMessage,
        onStartListening: startListening,
        onStopListening: stopListening,
        onVoiceCommand: handleVoiceCommand,
        onRefresh: () => runAction(loadDrafts),
        onProductTap: openProductEditor,
        onAddProduct: openAddProduct,
        onProfile: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  ProfileScreen(localeController: widget.localeController),
            ),
          );
          if (mounted) {
            await widget.voiceAssistantController.setLanguage(
              widget.localeController.locale.languageCode,
            );
          }
        },
        onSignOut: _handleSignOut,
        archivedProducts: archivedProducts,
        onRepublishArchived: publishArchivedProduct,
        voiceMatchedProductId: voiceMatchedProductId,
        scrollController: homeScrollController,
        onScrollToProduct: () => scrollToVoiceMatchedProduct(),
        initialLoading: initialProductsLoading,
        initialError: initialProductsError,
        onRetry: () => loadDrafts().catchError((_) {}),
        productItemKeys: productItemKeys,
        onUpdatePublication: updatePublication,
        speechService: widget.voiceAssistantController.speechService,
      );
    }

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: UiText.get(context, 'backProducts'),
          icon: const Icon(Icons.arrow_back),
          onPressed: returnHome,
        ),
        title: Text(
          editingProductId == null
              ? UiText.get(context, 'addProduct')
              : UiText.get(context, 'editProductScreen'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (editingProductId == null) ...[
            CatalogGenerationSection(
              inputController: inputController,
              loading: loading,
              speechAvailable: speechAvailable,
              isListening: isListening,
              speechMessage: speechMessage,
              onGenerate: generateCatalog,
              onStartListening: startCatalogListening,
              onStopListening: stopCatalogListening,
            ),
            const Divider(height: 32),
          ],

          ProductEditorSection(
            titleController: titleController,
            descriptionController: descriptionController,
            categoryController: categoryController,
            priceController: priceController,
            loading: loading,
            editingProductId: editingProductId,
            savedProductId: savedProductId,
            selectedImageBytes: selectedImageBytes,

            originalImageUrl: editingProductId == null
                ? null
                : draftImageComparisons[editingProductId]?['original_url']
                      ?.toString(),

            enhancedImageUrl: editingProductId == null
                ? null
                : draftImageComparisons[editingProductId]?['enhanced_url']
                      ?.toString(),

            selectedImageVersion: editingProductId == null
                ? 'original'
                : draftImageComparisons[editingProductId]?['selected_image']
                          ?.toString() ??
                      'original',

            onPickImage: pickProductImage,

            onRemoveImage: () {
              setState(() {
                selectedImage = null;
                selectedImageBytes = null;
              });
            },

            onSave: saveDraft,

            onCancelEditing: () {
              setState(() {
                editingProductId = null;
                savedProductId = null;
                generatedDraft = null;

                titleController.clear();
                descriptionController.clear();
                categoryController.text = 'other';
                priceController.clear();
                _clearInvestmentAndSuggestionState();
                inputController.clear();

                selectedImage = null;
                selectedImageBytes = null;

                message = UiText.get(context, 'cancelledEditing');
                currentView = CatalogView.home;
              });
            },

            canTestEnhancement:
                selectedImageBytes != null ||
                (editingProductId != null &&
                    draftImagePaths.containsKey(editingProductId)),

            onTestImageEnhancement: testEditorImageEnhancement,

            onSelectOriginal: () => selectEditorImage('original'),
            onSelectEnhanced: () => selectEditorImage('enhanced'),
            laborHoursController: laborHoursController,
            laborRateController: laborRateController,
            packagingCostController: packagingCostController,
            overheadCostController: overheadCostController,
            priceSuggestion: priceSuggestion,
            suggestingPrice: suggestingPrice,
            onRecalculatePrice: recalculatePriceSuggestion,
            onApplySuggestedPrice: applySuggestedPrice,
            materialsCostController: materialsCostController,

            onDeleteSavedImage: deleteSavedImage,
          ),

          const Divider(height: 32),

          if (message.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              message,
              style: TextStyle(color: Theme.of(context).colorScheme.primary),
            ),
          ],
        ],
      ),
      bottomNavigationBar: VoiceAssistantSection(
        controller: voiceInputController,
        loading: loading,
        speechAvailable: speechAvailable,
        isListening: isListening,
        speechMessage: speechMessage,
        onStartListening: startListening,
        onStopListening: stopListening,
        onSubmit: handleVoiceCommand,
      ),
    );
  }
}
