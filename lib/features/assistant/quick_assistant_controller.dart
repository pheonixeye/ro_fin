import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'assistant_controller.dart';

/// Marks the quick-assistant panel subtree where route pushes are disabled
/// because the panel uses its own Navigator above the app's GoRouter.
class QuickAssistantScope extends InheritedWidget {
  const QuickAssistantScope({super.key, required super.child});

  static bool isActive(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<QuickAssistantScope>() !=
        null;
  }

  @override
  bool updateShouldNotify(covariant QuickAssistantScope oldWidget) => false;
}

class QuickAssistantSession {
  const QuickAssistantSession({
    this.id = 0,
    this.active = false,
    this.initialized = false,
    this.startMessageIndex = 0,
  });

  /// Increments for every activation so the quick panel can reset its
  /// listening state and auto-start a new voice capture.
  final int id;

  final bool active;

  /// True after the host has checked native launch intent at startup so
  /// LockGate knows whether quick mode is taking over.
  final bool initialized;

  /// Messages already present in the shared assistant before this quick
  /// session started; the quick panel only shows messages from this index on.
  final int startMessageIndex;
}

class QuickAssistantController extends Notifier<QuickAssistantSession> {
  @override
  QuickAssistantSession build() => const QuickAssistantSession();

  void markInitialized() {
    state = QuickAssistantSession(
      id: state.id,
      active: state.active,
      initialized: true,
      startMessageIndex: state.startMessageIndex,
    );
  }

  void activate() {
    final startIndex = ref.read(assistantProvider).messages.length;
    state = QuickAssistantSession(
      id: state.id + 1,
      active: true,
      initialized: state.initialized,
      startMessageIndex: startIndex,
    );
  }

  void dismiss() {
    if (!state.active) {
      return;
    }
    state = QuickAssistantSession(
      id: state.id,
      initialized: state.initialized,
      startMessageIndex: state.startMessageIndex,
    );
  }
}

final quickAssistantProvider =
    NotifierProvider<QuickAssistantController, QuickAssistantSession>(
      QuickAssistantController.new,
    );
