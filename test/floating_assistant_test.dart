import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rofin/core/ai/assistant_settings.dart';
import 'package:rofin/core/services/floating_assistant_service.dart';

void main() {
  test('assistant config persists the floating assistant toggle', () {
    const config = AssistantConfig(floatingAssistantEnabled: true);
    final restored = AssistantConfig.fromMap(config.toMap());

    expect(restored.floatingAssistantEnabled, isTrue);
    expect(
      config.copyWith(floatingAssistantEnabled: false).floatingAssistantEnabled,
      isFalse,
    );
    expect(const AssistantConfig().floatingAssistantEnabled, isFalse);
  });

  test('method-channel platform is inert on non-Android hosts', () async {
    final platform = MethodChannelFloatingAssistantPlatform();
    expect(platform.isSupported, Platform.isAndroid);
    expect(await platform.isOverlayPermissionGranted(), isFalse);
    expect(await platform.requestOverlayPermission(), isFalse);
    expect(await platform.startBubble(), isFalse);
    await platform.stopBubble();
    expect(await platform.consumePendingQuickVoice(), isFalse);
    await platform.exitQuickVoice();
    platform.dispose();
  });
}
