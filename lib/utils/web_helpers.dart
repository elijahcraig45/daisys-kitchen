import 'web_helpers_stub.dart'
    if (dart.library.html) 'web_helpers_web.dart' as impl;

class WebHelpers {
  const WebHelpers._();

  static String? readLocal(String key) => impl.readLocal(key);

  static void writeLocal(String key, String? value) =>
      impl.writeLocal(key, value);

  static void openExternalUrl(String url) => impl.openExternalUrl(url);

  static void openPrintDocument(String htmlDocument) =>
      impl.openPrintDocument(htmlDocument);

  static void acquireWakeLock() => impl.acquireWakeLock();

  static void releaseWakeLock() => impl.releaseWakeLock();

  static void playTimerChime() => impl.playTimerChime();
}
