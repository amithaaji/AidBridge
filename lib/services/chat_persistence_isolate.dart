import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

/// Chat persistence running entirely in a background isolate.
///
/// All disk I/O happens in a separate memory heap and OS thread.
/// The main isolate communicates via SendPort (fire-and-forget for writes,
/// request-response for reads). This guarantees ZERO interference with
/// Nearby Connections discovery, relay, and resume paths.
class ChatPersistenceService {
  Isolate? _isolate;
  SendPort? _commandPort;
  bool _ready = false;

  bool get isReady => _ready;

  /// Spawn the background isolate. Pass the app's documents directory path.
  /// This is the ONLY async init call — runs once at startup.
  Future<void> init(String documentsPath) async {
    try {
      final initPort = ReceivePort();

      _isolate = await Isolate.spawn(
        _persistenceIsolateMain,
        [initPort.sendPort, documentsPath],
      );

      // The isolate sends back its command port as the first message
      _commandPort = await initPort.first as SendPort;
      _ready = true;
      print('PERSIST: Background isolate ready');
    } catch (e) {
      print('PERSIST: Failed to spawn isolate: $e');
      // App continues without persistence — mesh is unaffected
    }
  }

  /// Fire-and-forget: save a message to disk.
  /// Cost on main isolate: ~microseconds (just a SendPort.send).
  void saveMessage(Map<String, String> message) {
    if (!_ready) return;
    _commandPort!.send(['save', message]);
  }

  /// Request-response: load all chat history from disk.
  /// The actual file read happens in the background isolate.
  /// Main isolate event loop stays free while waiting.
  Future<List<Map<String, String>>> loadHistory() async {
    if (!_ready) return [];

    final responsePort = ReceivePort();
    _commandPort!.send(['load', responsePort.sendPort]);

    final result = await responsePort.first;
    responsePort.close();

    if (result is List) {
      return result
          .map((e) => Map<String, String>.from(e as Map))
          .toList();
    }
    return [];
  }

  /// Fire-and-forget: persist seen message IDs to disk.
  void flushSeenIds(Set<String> ids) {
    if (!_ready) return;
    _commandPort!.send(['flushSeen', ids.toList()]);
  }

  /// Request-response: load seen IDs from disk (used once at startup).
  Future<Set<String>> loadSeenIds() async {
    if (!_ready) return {};

    final responsePort = ReceivePort();
    _commandPort!.send(['loadSeen', responsePort.sendPort]);

    final result = await responsePort.first;
    responsePort.close();

    if (result is List) {
      return Set<String>.from(result.cast<String>());
    }
    return {};
  }

  /// Flush pending writes and shut down the isolate.
  void dispose() {
    if (_ready) {
      _commandPort!.send(['shutdown', null]);
    }
    _isolate?.kill(priority: Isolate.beforeNextEvent);
    _isolate = null;
    _ready = false;
  }
}

// ──────────────────────────────────────────────────────────────────────────────
// BACKGROUND ISOLATE — runs in completely separate memory space and OS thread.
// No Flutter engine, no platform channels, no Nearby Connections interaction.
// ──────────────────────────────────────────────────────────────────────────────

@pragma('vm:entry-point')
void _persistenceIsolateMain(List<dynamic> args) {
  final callerSendPort = args[0] as SendPort;
  final documentsPath = args[1] as String;

  final commandPort = ReceivePort();
  // Send our command port back to the main isolate
  callerSendPort.send(commandPort.sendPort);

  final chatFile = File('$documentsPath/mesh_chat_history.jsonl');
  final seenIdsFile = File('$documentsPath/mesh_seen_ids.json');

  // Write buffer for batched chat persistence
  final List<String> writeBuffer = [];
  Timer? flushTimer;

  void flushWriteBuffer() {
    if (writeBuffer.isEmpty) return;

    try {
      final sink = chatFile.openWrite(mode: FileMode.append);
      for (final line in writeBuffer) {
        sink.writeln(line);
      }
      sink.close();
      writeBuffer.clear();
    } catch (e) {
      print('PERSIST_ISOLATE: Chat write error: $e');
    }
  }

  commandPort.listen((message) {
    final msg = message as List;
    final cmd = msg[0] as String;
    final payload = msg[1];

    switch (cmd) {
      // ── Fire-and-forget: buffer a message for batched write ──
      case 'save':
        try {
          final encoded = jsonEncode(payload);
          writeBuffer.add(encoded);

          // Batch flush: every 2 seconds OR when buffer reaches 10 messages
          flushTimer?.cancel();
          if (writeBuffer.length >= 10) {
            flushWriteBuffer();
          } else {
            flushTimer = Timer(const Duration(seconds: 2), flushWriteBuffer);
          }
        } catch (e) {
          print('PERSIST_ISOLATE: Save encode error: $e');
        }
        break;

      // ── Request-response: read all chat history ──
      case 'load':
        final responsePort = payload as SendPort;
        try {
          if (chatFile.existsSync()) {
            final lines = chatFile.readAsLinesSync();
            final messages = lines
                .where((line) => line.trim().isNotEmpty)
                .map((line) {
                  try {
                    return jsonDecode(line) as Map;
                  } catch (_) {
                    return null;
                  }
                })
                .where((m) => m != null)
                .map((m) => Map<String, String>.from(m!.map(
                    (k, v) => MapEntry(k.toString(), v.toString()))))
                .toList();
            responsePort.send(messages);
          } else {
            responsePort.send(<Map<String, String>>[]);
          }
        } catch (e) {
          print('PERSIST_ISOLATE: Chat read error: $e');
          responsePort.send(<Map<String, String>>[]);
        }
        break;

      // ── Fire-and-forget: persist seen message IDs ──
      case 'flushSeen':
        try {
          final ids = payload as List;
          // Keep only last 1000 IDs to cap file size
          final trimmed = ids.length > 1000
              ? ids.sublist(ids.length - 1000)
              : ids;
          seenIdsFile.writeAsStringSync(jsonEncode(trimmed));
        } catch (e) {
          print('PERSIST_ISOLATE: Seen IDs write error: $e');
        }
        break;

      // ── Request-response: load seen IDs ──
      case 'loadSeen':
        final responsePort = payload as SendPort;
        try {
          if (seenIdsFile.existsSync()) {
            final content = seenIdsFile.readAsStringSync();
            final ids = (jsonDecode(content) as List).cast<String>();
            responsePort.send(ids);
          } else {
            responsePort.send(<String>[]);
          }
        } catch (e) {
          print('PERSIST_ISOLATE: Seen IDs read error: $e');
          responsePort.send(<String>[]);
        }
        break;

      // ── Graceful shutdown: flush pending writes ──
      case 'shutdown':
        flushTimer?.cancel();
        flushWriteBuffer();
        commandPort.close();
        break;
    }
  });
}
