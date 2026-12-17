import 'dart:convert';
// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;

String? readLocal(String key) {
  try {
    return html.window.localStorage[key];
  } catch (_) {
    return null;
  }
}

void writeLocal(String key, String? value) {
  try {
    if (value == null) {
      html.window.localStorage.remove(key);
    } else {
      html.window.localStorage[key] = value;
    }
  } catch (_) {
    // Private browsing modes may block storage writes.
  }
}

void openExternalUrl(String url) {
  final trimmed = url.trim();
  if (!trimmed.startsWith('https://') && !trimmed.startsWith('http://')) {
    return;
  }
  html.window.open(trimmed, '_blank');
}

void openPrintDocument(String htmlDocument) {
  final bytes = utf8.encode(htmlDocument);
  final blob = html.Blob([bytes], 'text/html;charset=utf-8');
  final url = html.Url.createObjectUrlFromBlob(blob);
  html.window.open(url, '_blank');
  Future<void>.delayed(const Duration(seconds: 30), () {
    html.Url.revokeObjectUrl(url);
  });
}

void _runInlineScript(String source) {
  try {
    final script = html.ScriptElement()..text = source;
    html.document.head?.append(script);
    script.remove();
  } catch (_) {}
}

void acquireWakeLock() {
  _runInlineScript('''
    (function() {
      if (!('wakeLock' in navigator)) return;
      window.__daisysWakeWanted = true;
      async function grab() {
        if (!window.__daisysWakeWanted || document.visibilityState !== 'visible') return;
        try {
          if (window.__daisysWakeSentinel) return;
          const s = await navigator.wakeLock.request('screen');
          window.__daisysWakeSentinel = s;
          s.addEventListener('release', () => { window.__daisysWakeSentinel = null; });
        } catch (_) {}
      }
      grab();
      if (!window.__daisysWakeListener) {
        window.__daisysWakeListener = true;
        document.addEventListener('visibilitychange', grab);
      }
    })();
  ''');
}

void releaseWakeLock() {
  _runInlineScript('''
    (function() {
      window.__daisysWakeWanted = false;
      if (window.__daisysWakeSentinel) {
        try { window.__daisysWakeSentinel.release(); } catch (_) {}
        window.__daisysWakeSentinel = null;
      }
    })();
  ''');
}

void playTimerChime() {
  _runInlineScript('''
    (function() {
      try {
        const Ctx = window.AudioContext || window.webkitAudioContext;
        if (!Ctx) return;
        const ctx = new Ctx();
        const notes = [523.25, 659.25, 783.99];
        notes.forEach((freq, idx) => {
          const osc = ctx.createOscillator();
          const gain = ctx.createGain();
          osc.type = 'sine';
          osc.frequency.value = freq;
          const start = ctx.currentTime + idx * 0.16;
          gain.gain.setValueAtTime(0.001, start);
          gain.gain.exponentialRampToValueAtTime(0.18, start + 0.03);
          gain.gain.exponentialRampToValueAtTime(0.0001, start + 0.55);
          osc.connect(gain);
          gain.connect(ctx.destination);
          osc.start(start);
          osc.stop(start + 0.6);
        });
      } catch (_) {}
    })();
  ''');
}
