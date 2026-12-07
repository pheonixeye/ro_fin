import 'ai_models.dart';

/// Abstraction for any 100% offline, on-device AI parser that converts natural
/// language voice/text orders into structured [AiParsedCommand] objects.
abstract class LocalAiEngine {
  String get id;
  String get displayNameEn;
  String get displayNameAr;

  Future<AiParsedCommand> parse({
    required String input,
    required AiContext context,
  });
}
