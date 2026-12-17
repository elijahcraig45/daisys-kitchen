final Map<String, String> _memoryStorage = <String, String>{};

String? readLocal(String key) => _memoryStorage[key];

void writeLocal(String key, String? value) {
  if (value == null) {
    _memoryStorage.remove(key);
  } else {
    _memoryStorage[key] = value;
  }
}

void openExternalUrl(String url) {}

void openPrintDocument(String htmlDocument) {}

void acquireWakeLock() {}

void releaseWakeLock() {}

void playTimerChime() {}
