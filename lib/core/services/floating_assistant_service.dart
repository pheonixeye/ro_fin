import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum FloatingAssistantEvent { quickVoiceRequested, quickVoiceBackPressed }

/// Bridge to Android's floating-assistant bubble and translucent quick mode.
///
/// The Android side draws the system overlay bubble and toggles the window
/// background between opaque (normal app) and transparent (quick assistant).
/// Rofin's data and speech models stay in the single existing Flutter engine.
abstract class FloatingAssistantPlatform {
  bool get isSupported;

  Future<bool> isOverlayPermissionGranted();
  Future<bool> requestOverlayPermission();
  Future<bool> startBubble();
  Future<void> stopBubble();

  /// Consumes a quick-voice request that arrived before Dart was listening
  /// (for example when Android cold-starts MainActivity from the bubble).
  Future<bool> consumePendingQuickVoice();

  /// Restores the normal window and returns to the previously used app.
  Future<void> exitQuickVoice();

  void setEventHandler(
    Future<void> Function(FloatingAssistantEvent event)? handler,
  );

  void dispose();
}

class MethodChannelFloatingAssistantPlatform
    implements FloatingAssistantPlatform {
  static const MethodChannel _channel = MethodChannel(
    'rofin/floating_assistant',
  );

  Future<void> Function(FloatingAssistantEvent event)? _handler;
  bool _handlerInstalled = false;

  @override
  bool get isSupported => !kIsWeb && Platform.isAndroid;

  Future<dynamic> _invoke(String method, [dynamic arguments]) async {
    if (!isSupported) {
      return null;
    }
    try {
      return await _channel.invokeMethod<dynamic>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<void> _handleNativeCall(MethodCall call) async {
    final handler = _handler;
    if (handler == null) {
      return;
    }
    switch (call.method) {
      case 'quickVoiceRequested':
        await handler(FloatingAssistantEvent.quickVoiceRequested);
        break;
      case 'quickVoiceBackPressed':
        await handler(FloatingAssistantEvent.quickVoiceBackPressed);
        break;
    }
  }

  @override
  Future<bool> isOverlayPermissionGranted() async {
    return await _invoke('isOverlayPermissionGranted') == true;
  }

  @override
  Future<bool> requestOverlayPermission() async {
    return await _invoke('requestOverlayPermission') == true;
  }

  @override
  Future<bool> startBubble() async {
    return await _invoke('startFloatingBubble') == true;
  }

  @override
  Future<void> stopBubble() async {
    await _invoke('stopFloatingBubble');
  }

  @override
  Future<bool> consumePendingQuickVoice() async {
    return await _invoke('consumePendingQuickVoice') == true;
  }

  @override
  Future<void> exitQuickVoice() async {
    await _invoke('exitQuickVoice');
  }

  @override
  void setEventHandler(
    Future<void> Function(FloatingAssistantEvent event)? handler,
  ) {
    _handler = handler;
    if (handler != null && !_handlerInstalled) {
      _channel.setMethodCallHandler(_handleNativeCall);
      _handlerInstalled = true;
    }
  }

  @override
  void dispose() {
    _handler = null;
    if (_handlerInstalled) {
      _channel.setMethodCallHandler(null);
      _handlerInstalled = false;
    }
  }
}

final floatingAssistantPlatformProvider = Provider<FloatingAssistantPlatform>((
  ref,
) {
  final platform = MethodChannelFloatingAssistantPlatform();
  ref.onDispose(platform.dispose);
  return platform;
});
