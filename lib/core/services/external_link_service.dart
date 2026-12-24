import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

typedef ExternalLinkOpener = Future<bool> Function(Uri uri);

/// Opens a link in another app (normally the system browser).
///
/// Rofin itself has no `INTERNET` permission. `externalApplication` mode
/// hands the HTTPS URL to the browser through an Android intent, so any
/// network traffic belongs to the browser, not to Rofin.
final externalLinkOpenerProvider = Provider<ExternalLinkOpener>((ref) {
  return (Uri uri) async {
    if (uri.scheme != 'https' || uri.host.isEmpty) {
      return false;
    }
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  };
});
