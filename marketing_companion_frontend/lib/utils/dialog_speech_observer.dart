import 'dart:async';

import 'package:flutter/material.dart';
import '../services/speech_service.dart';

class DialogSpeechObserver extends NavigatorObserver {
  final SpeechService speechService;

  DialogSpeechObserver({required this.speechService});

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);

    // PopupRoute covers showDialog / AlertDialog / ModalBottomSheet across the whole app.
    if (route is PopupRoute) {
      unawaited(speechService.stopSpeaking());
    }
  }
}