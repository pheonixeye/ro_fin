import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/services/floating_assistant_service.dart';
import 'assistant_controller.dart';
import 'quick_assistant_controller.dart';
import 'quick_assistant_overlay.dart';

/// Keeps the native floating bubble in sync with the persisted setting and
/// hosts the translucent quick-assistant panel above the normal app UI.
class QuickAssistantHost extends ConsumerStatefulWidget {
  const QuickAssistantHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<QuickAssistantHost> createState() => _QuickAssistantHostState();
}

class _QuickAssistantHostState extends ConsumerState<QuickAssistantHost>
    with WidgetsBindingObserver {
  FloatingAssistantPlatform? _platform;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final platform = ref.read(floatingAssistantPlatformProvider);
    _platform = platform;
    platform.setEventHandler(_onPlatformEvent);
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _platform?.setEventHandler(null);
    super.dispose();
  }

  Future<void> _bootstrap() async {
    final platform = _platform;
    if (platform != null && platform.isSupported) {
      // Consume a cold-start quick request before LockGate can prompt.
      try {
        await _consumeQuickVoiceIfPending();
      } catch (_) {
        // Even if the platform channel fails, the lock gate must initialize.
      }
      if (!mounted) {
        return;
      }
      ref.read(quickAssistantProvider.notifier).markInitialized();
      await _syncBubble();
    } else if (mounted) {
      ref.read(quickAssistantProvider.notifier).markInitialized();
    }
  }

  Future<void> _syncBubble() async {
    final platform = _platform;
    if (platform == null || !platform.isSupported) {
      return;
    }
    final config = ref.read(assistantConfigProvider);
    if (!config.floatingAssistantEnabled) {
      await platform.stopBubble();
      return;
    }
    final granted = await platform.isOverlayPermissionGranted();
    if (!mounted) {
      return;
    }
    if (!granted) {
      await platform.stopBubble();
      await ref
          .read(assistantConfigProvider.notifier)
          .setFloatingAssistantEnabled(false);
      return;
    }
    final started = await platform.startBubble();
    if (!started && mounted) {
      await ref
          .read(assistantConfigProvider.notifier)
          .setFloatingAssistantEnabled(false);
    }
  }

  Future<void> _consumeQuickVoiceIfPending() async {
    final platform = _platform;
    if (platform == null || !platform.isSupported) {
      return;
    }
    final pending = await platform.consumePendingQuickVoice();
    if (pending) {
      await _activateQuickAssistant();
    }
  }

  Future<void> _onPlatformEvent(FloatingAssistantEvent event) async {
    switch (event) {
      case FloatingAssistantEvent.quickVoiceRequested:
        // Activate immediately without waiting for another platform round-trip
        // so the lock gate cannot race the incoming quick request.
        await _activateQuickAssistant();
        await _platform?.consumePendingQuickVoice();
        break;
      case FloatingAssistantEvent.quickVoiceBackPressed:
        await _dismissQuickAssistant();
        break;
    }
  }

  Future<void> _activateQuickAssistant() async {
    if (!mounted) {
      return;
    }
    final assistant = ref.read(assistantProvider.notifier);
    if (ref.read(assistantProvider).isListening) {
      await assistant.cancelVoiceCapture();
      if (!mounted) {
        return;
      }
    }
    ref.read(quickAssistantProvider.notifier).activate();
  }

  Future<void> _dismissQuickAssistant() async {
    if (!ref.read(quickAssistantProvider).active) {
      return;
    }
    if (ref.read(assistantProvider).isListening) {
      await ref.read(assistantProvider.notifier).cancelVoiceCapture();
    }
    final platform = _platform;
    if (platform != null && platform.isSupported) {
      await platform.exitQuickVoice();
    }
    if (mounted) {
      ref.read(quickAssistantProvider.notifier).dismiss();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_syncBubble());
      return;
    }
    if (state == AppLifecycleState.paused &&
        ref.read(quickAssistantProvider).active) {
      unawaited(_dismissQuickAssistant());
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(quickAssistantProvider);
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Offstage(offstage: session.active, child: widget.child),
        if (session.active)
          // Provide an Overlay/Navigator inside the builder-level host so
          // tooltips, date pickers, and assistant cards work in quick mode.
          // HeroControllerScope.none avoids sharing MaterialApp's hero controller.
          HeroControllerScope.none(
            child: Navigator(
              key: ValueKey<int>(session.id),
              onGenerateRoute: (_) => PageRouteBuilder<void>(
                opaque: false,
                barrierDismissible: false,
                transitionDuration: Duration.zero,
                reverseTransitionDuration: Duration.zero,
                pageBuilder: (context, animation, secondaryAnimation) =>
                    QuickAssistantOverlay(
                      startMessageIndex: session.startMessageIndex,
                      onDismiss: _dismissQuickAssistant,
                    ),
              ),
            ),
          ),
      ],
    );
  }
}
