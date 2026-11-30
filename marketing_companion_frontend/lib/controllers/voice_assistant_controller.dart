import 'dart:async';

import 'package:flutter/foundation.dart';

import '../services/speech_service.dart';

class VoiceAssistantController extends ChangeNotifier {
  final SpeechService speechService = SpeechService();

  bool speechAvailable = false;
  bool isListening = false;
  bool initialized = false;

  String speechMessage = '';
  String languageCode = 'en';

  VoidCallback? _onSpeechFinishedCallback;
  Future<void>? _initializationFuture;

  Future<void> initialize({String language = 'en'}) {
    languageCode = language;
    return _initializationFuture ??= _initialize();
  }

  Future<void> setLanguage(String language) async {
    languageCode = language;
    await speechService.initializeTts(language: language);
    notifyListeners();
  }

  Future<void> _initialize() async {
    final available = await speechService.initializeSpeech(
      onStatus: (status) {
        final wasListening = isListening;
        isListening = status == 'listening';

        if (status == 'done' || status == 'notListening') {
          isListening = false;
          if (wasListening) {
            final callback = _onSpeechFinishedCallback;
            _onSpeechFinishedCallback = null;
            callback?.call();
          }
        }

        notifyListeners();
      },
      onError: (error) {
        isListening = false;
        _onSpeechFinishedCallback = null;
        speechMessage = error;
        notifyListeners();
      },
    );

    speechAvailable = available;

    speechMessage = available
        ? 'Voice input is ready.'
        : 'Speech recognition is unavailable on this device.';

    await speechService.initializeTts(language: languageCode);

    initialized = true;
    notifyListeners();
  }

  Future<void> startListening({
    required Function(String) onResult,
    VoidCallback? onSpeechFinished,
  }) async {
    if (!speechAvailable || isListening) return;

    _onSpeechFinishedCallback = onSpeechFinished;
    speechMessage = 'Listening...';
    notifyListeners();

    await speechService.startListening(
      onResult: onResult,
      languageCode: languageCode,
    );
  }

  Future<void> stopListening() async {
    _onSpeechFinishedCallback = null;
    await speechService.stopListening();

    isListening = false;
    speechMessage = 'Voice input captured.';

    notifyListeners();
  }

  Future<void> speak(String text) {
    return speechService.speak(text);
  }

  Future<void> speakCatalogSummary(Map<String, dynamic> draft) {
    return speechService.speakCatalogSummary(draft);
  }

  Future<void> stopSpeaking() {
    return speechService.stopSpeaking();
  }

  @override
  void dispose() {
    unawaited(speechService.stopListening());
    unawaited(speechService.stopSpeaking());
    super.dispose();
  }
}