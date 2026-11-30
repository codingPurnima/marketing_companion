import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../config/app_config.dart';

class SpeechService {
  final SpeechToText _speech = SpeechToText();
  final FlutterTts _fallbackTts = FlutterTts();
  final AudioPlayer _audioPlayer = AudioPlayer();

  String _currentLanguage = 'en-IN';
  final Map<String, Uint8List> _audioCache = {};
  int _speakGeneration = 0;

  Future<bool> initializeSpeech({
    required Function(String) onStatus,
    required Function(String) onError,
  }) async {
    try {
      return await _speech.initialize(
        onStatus: onStatus,
        onError: (error) => onError(error.errorMsg),
      );
    } catch (e) {
      debugPrint('Speech initialization error: $e');
      return false;
    }
  }

  Future<void> startListening({
    required Function(String) onResult,
    String languageCode = 'en',
  }) async {
    await stopSpeaking();

    final localeId = languageCode == 'hi' ? 'hi_IN' : 'en_IN';

    await _speech.listen(
      onResult: (result) => onResult(result.recognizedWords),
      listenFor: const Duration(minutes: 1),
      pauseFor: const Duration(seconds: 4),
      partialResults: true,
      localeId: localeId,
    );
  }

  Future<void> stopListening() async {
    await _speech.stop();
  }

  Future<void> initializeTts({String language = 'en'}) async {
    _currentLanguage = language == 'hi' ? 'hi-IN' : 'en-IN';
    try {
      await _fallbackTts.setLanguage(_currentLanguage);
      await _fallbackTts.setSpeechRate(0.45);
      await _fallbackTts.setPitch(1.0);
      await _fallbackTts.awaitSpeakCompletion(true);
    } catch (e) {
      debugPrint('Fallback TTS initialization error: $e');
    }
  }

  String _detectLanguage(String text) {
    final hasDevanagari = RegExp(r'[\u0900-\u097F]').hasMatch(text);
    return hasDevanagari ? 'hi-IN' : _currentLanguage;
  }

  Future<Uint8List?> _fetchNeuralTtsBytes(String text, String language) async {
    final cacheKey = '$language::$text';
    if (_audioCache.containsKey(cacheKey)) {
      return _audioCache[cacheKey];
    }

    final token = supabase.auth.currentSession?.accessToken;
    if (token == null) return null;

    final response = await http
        .post(
          Uri.parse('$apiBaseUrl/api/v1/voice/tts'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'text': text,
            'language': language,
          }),
        )
        .timeout(const Duration(seconds: 8));

    if (response.statusCode >= 200 &&
        response.statusCode < 300 &&
        response.bodyBytes.isNotEmpty) {
      if (_audioCache.length > 40) {
        _audioCache.remove(_audioCache.keys.first);
      }
      _audioCache[cacheKey] = response.bodyBytes;
      return response.bodyBytes;
    }
    return null;
  }

  Future<void> _playBytes(Uint8List bytes, int gen) async {
    if (gen != _speakGeneration) return;

    if (!kIsWeb) {
      try {
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/tts_current.mp3');
        await file.writeAsBytes(bytes, flush: true);
        if (gen != _speakGeneration) return;
        await _audioPlayer.stop();
        await _audioPlayer.play(DeviceFileSource(file.path));
        return;
      } catch (e) {
        debugPrint('Temp file audio playback failed, trying BytesSource: $e');
      }
    }

    if (gen != _speakGeneration) return;
    await _audioPlayer.stop();
    await _audioPlayer.play(BytesSource(bytes));
  }

  Future<void> speak(String text) async {
    final cleaned = text.trim();
    if (cleaned.isEmpty) return;

    final gen = ++_speakGeneration;
    final lang = _detectLanguage(cleaned);

    try {
      await _audioPlayer.stop();
      await _fallbackTts.stop();
    } catch (_) {}

    try {
      final bytes = await _fetchNeuralTtsBytes(cleaned, lang);
      if (gen != _speakGeneration) return;
      if (bytes != null) {
        await _playBytes(bytes, gen);
        return;
      }
    } catch (e) {
      debugPrint('Neural TTS failed, falling back to device TTS: $e');
    }

    if (gen != _speakGeneration) return;

    try {
      await _fallbackTts.setLanguage(lang);
      await _fallbackTts.speak(cleaned);
    } catch (e) {
      debugPrint('Fallback TTS playback error: $e');
    }
  }

  /// Converts raw/technical errors into warm, natural spoken messages.
  Future<void> speakError(
    Object error, {
    bool isHindi = false,
    String? fallbackMessage,
  }) async {
    final raw = error.toString().toLowerCase();

    final isOverloadedOrUnavailable = raw.contains('503') ||
        raw.contains('429') ||
        raw.contains('overloaded') ||
        raw.contains('unavailable') ||
        raw.contains('rate limit') ||
        raw.contains('ai service') ||
        raw.contains('gemini');

    final isNetwork = raw.contains('socket') ||
        raw.contains('connection') ||
        raw.contains('timeout') ||
        raw.contains('network') ||
        raw.contains('session has expired');

    final message = fallbackMessage ??
        (isHindi
            ? (isOverloadedOrUnavailable
                ? 'माफ़ कीजिए, हमारी AI सेवा अभी व्यस्त है। कृपया थोड़ी देर बाद फिर कोशिश करें।'
                : isNetwork
                    ? 'इंटरनेट कनेक्शन में समस्या आ रही है। कृपया अपना नेटवर्क जांचें।'
                    : 'माफ़ कीजिए, अभी यह काम पूरा नहीं हो सका। कृपया दोबारा कोशिश करें।')
            : (isOverloadedOrUnavailable
                ? 'Sorry, our AI service is busy right now. Please try again in a moment.'
                : isNetwork
                    ? 'I am having trouble connecting to the network. Please check your connection and try again.'
                    : 'Sorry, I could not complete that right now. Please try again.'));

    await speak(message);
  }

  Future<void> speakCatalogSummary(Map<String, dynamic> draft) async {
    final title = draft['title']?.toString() ?? '';
    final description = draft['description']?.toString() ?? '';
    final category = draft['category']?.toString() ?? 'other';
    final explicitPrice = draft['price_inr'];
    final suggestedPrice = draft['price_suggestion'] is Map
        ? (draft['price_suggestion'] as Map)['suggested_price_inr']
        : null;

    final priceLine = explicitPrice != null
        ? 'Price: $explicitPrice rupees.'
        : suggestedPrice != null
            ? 'Suggested price: $suggestedPrice rupees based on your costs and market data.'
            : 'No price was provided.';

    final summary =
        'Your catalog draft is ready. Product title: $title. Category: $category. '
        '$priceLine Description: $description. Please review these details before saving.';

    await speak(summary);
  }

  Future<void> stopSpeaking() async {
    _speakGeneration++;
    try {
      await _audioPlayer.stop();
    } catch (_) {}
    try {
      await _fallbackTts.stop();
    } catch (_) {}
  }
}