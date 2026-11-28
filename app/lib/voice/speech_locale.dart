/// Resolves the app's language to the tag reported by the on-device service.
/// Mandarin's specific language code can differ from the Chinese macrolanguage.
String onDeviceSpeechLocale(String requested, Map<String, dynamic>? support) {
  if (support?['status'] != 'known') return requested;
  String normalized(String tag) => tag.replaceAll('_', '-').toLowerCase();
  final candidates = [
    requested,
    if (normalized(requested) == 'zh-tw') 'cmn-Hant-TW',
  ];
  List<String> tags(String key) =>
      (support?[key] as List? ?? []).cast<String>();
  final installed = tags('installed');
  // Prefer an already installed equivalent model to another download.
  for (final offered in [
    installed,
    [...installed, ...tags('pending'), ...tags('supported')],
  ]) {
    for (final candidate in candidates) {
      for (final actual in offered) {
        if (normalized(actual) == normalized(candidate)) {
          return actual.replaceAll('_', '-');
        }
      }
    }
  }
  return requested;
}
