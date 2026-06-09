import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:cryptography/cryptography.dart';
import 'package:path_provider/path_provider.dart';
import '../models/contact.dart';
import '../storage/storage_service.dart';
import 'auth_service.dart';
import 'chat_persistence_isolate.dart';
import 'crypto_service.dart';
import 'location_service.dart';
import 'mesh_service.dart';
import '../platform/nearby_service.dart';

class AppState extends ChangeNotifier with WidgetsBindingObserver {
  final AuthService auth = AuthService();
  final StorageService storage = StorageService();
  final CryptoService crypto = CryptoService();
  final LocationService locationService = LocationService();
  late final MeshService mesh;
  late final NearbyService nearby;

  // ── Persistence isolate (separate memory + OS thread) ──
  final ChatPersistenceService _persistence = ChatPersistenceService();
  Timer? _seenIdFlushTimer;

  String? userId;
  bool isMeshStarted = false;
  bool isInitializing = true; // Show loading while checking stored session
  bool isChatHistoryLoaded = false; // True after deferred history load completes
  List<Map<String, String>> messages = [];
  Map<String, String> discoveredUsers = {};
  
  // Actual Bluetooth connection count (relay nodes)
  int connectedRelayCount = 0;
  
  Contact? activeRecipient;

  AppState() {
    nearby = NearbyService();
    mesh = MeshService(storage, crypto, nearby);
    
    nearby.onDataReceived = (bytes) => mesh.handleIncomingBytes(bytes);
    
    // Listen for actual Bluetooth connection changes
    nearby.onConnectionCountChanged = (count) {
      connectedRelayCount = count;
      notifyListeners();
    };

    mesh.discoveredUsersStream.listen((users) {
      discoveredUsers = Map.from(users);
      notifyListeners();
    });
    
    // Register for app lifecycle events
    WidgetsBinding.instance.addObserver(this);
    
    // Auto-restore session on startup
    _tryRestoreSession();
  }

  Future<void> _tryRestoreSession() async {
    // 1. Spawn persistence isolate (separate memory space + OS thread)
    //    This runs ONCE and does NOT touch the main event loop after init.
    try {
      final dir = await getApplicationDocumentsDirectory();
      await _persistence.init(dir.path);

      // 2. Load seen IDs into memory BEFORE mesh processes any packets
      final seenIds = await _persistence.loadSeenIds();
      storage.initSeenIds(seenIds);

      // 3. Start periodic seen ID flush (fire-and-forget, ~microseconds per call)
      _seenIdFlushTimer = Timer.periodic(
        const Duration(seconds: 30),
        (_) => _persistence.flushSeenIds(storage.seenIds),
      );
    } catch (e) {
      print('APP_STATE: Persistence init failed (non-critical): $e');
      // App continues without persistence — mesh is unaffected
    }

    // 4. Original session restore — UNCHANGED
    final savedUid = await auth.getStoredUserId();
    if (savedUid != null) {
      await initializeUser(savedUid);
    }
    isInitializing = false;
    notifyListeners();

    // 5. Load chat history AFTER everything else — deferred, non-blocking.
    //    Mesh is already initialized. Discovery path is untouched.
    _loadChatHistoryDeferred();
  }

  /// Deferred chat history load — runs AFTER mesh init, AFTER UI is ready.
  /// The actual file read happens in the background isolate.
  /// Main isolate just awaits the response (event loop stays free).
  void _loadChatHistoryDeferred() async {
    if (!_persistence.isReady) return;

    try {
      final history = await _persistence.loadHistory();
      if (history.isNotEmpty) {
        // Prepend history before current session messages
        messages.insertAll(0, history);
        print('APP_STATE: Loaded ${history.length} messages from history');
      }
    } catch (e) {
      print('APP_STATE: Chat history load failed (non-critical): $e');
    }

    isChatHistoryLoaded = true;
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    
    if (state == AppLifecycleState.resumed && isMeshStarted) {
      // App came back to foreground - restart mesh to recover connections
      // ── ZERO chat I/O here. Discovery path is UNTOUCHED. ──
      print("APP_STATE: App resumed, restarting mesh...");
      nearby.restartMesh();
      // Immediately broadcast presence so peers discover us before next timer tick
      mesh.broadcastDiscovery();
    } else if (state == AppLifecycleState.paused) {
      print("APP_STATE: App paused");
      // Fire-and-forget: flush seen IDs to persistence isolate (~microseconds)
      if (_persistence.isReady) {
        _persistence.flushSeenIds(storage.seenIds);
      }
    }
  }

  @override
  void dispose() {
    // Flush seen IDs one last time before shutdown
    if (_persistence.isReady) {
      _persistence.flushSeenIds(storage.seenIds);
    }
    _seenIdFlushTimer?.cancel();
    _persistence.dispose();
    WidgetsBinding.instance.removeObserver(this);
    mesh.dispose();
    super.dispose();
  }

  Future<void> initializeUser(String uid) async {
    userId = uid;
    
    String? pub = await storage.getPublicKey();
    String? priv = await storage.getPrivateKey();
    
    SimpleKeyPair keyPair;
    if (pub == null || priv == null) {
      keyPair = await crypto.generateKeyPair();
      final pubStr = await crypto.keyToString(keyPair);
      final privStr = await crypto.privateKeyToString(keyPair);
      await storage.saveKeyPair(pubStr, privStr); 
    } else {
      keyPair = await crypto.restoreKeyPair(pub, priv);
    }

    await mesh.init(uid, keyPair);
    
      mesh.decryptedMessages.listen((packet) {
          final senderId = packet['sender']!;
          final senderPubKey = packet['senderPublicKey'];
          final rawText = packet['text']!;
          
          if (senderPubKey != null) {
            _autoAddSenderAsContact(senderId, senderPubKey);
          }
          
          // Decode payload: either JSON {"t":"...","l":"..."} or plain text (backward compat)
          String messageText;
          String? location;
          try {
            final decoded = jsonDecode(rawText);
            if (decoded is Map && decoded.containsKey('t')) {
              messageText = decoded['t'] as String;
              location = decoded['l'] as String?;
            } else {
              messageText = rawText;
            }
          } catch (_) {
            messageText = rawText;
          }
          
          final priority = classifyPriority(messageText);
          addMessage(senderId, messageText, priority: priority, location: location);
        });

    notifyListeners();
  }

  Future<void> _autoAddSenderAsContact(String senderId, String senderPubKey) async {
    final existing = await storage.getContactByUserId(senderId);
    if (existing == null) {
      await storage.addContact(
        userId: senderId,
        publicKey: senderPubKey,
      );
    }
    
    if (activeRecipient == null) {
      activeRecipient = Contact(
        id: senderId,
        userId: senderId,
        publicKey: senderPubKey,
      );
      notifyListeners();
    }
  }

  void setActiveRecipient(Contact? contact) {
    activeRecipient = contact;
    notifyListeners();
  }

  void startMesh() {
    if (userId != null) {
      nearby.startMesh(userId!);
      isMeshStarted = true;
      // Fetch location lazily AFTER discovery is started — non-blocking
      locationService.fetchAfterDiscovery();
      notifyListeners();
    }
  }

  void addMessage(String sender, String text, {String? recipientName, String? priority, String? location}) {
    final msg = {'sender': sender, 'text': text};
    if (recipientName != null) msg['recipientName'] = recipientName;
    if (priority != null) msg['priority'] = priority;
    if (location != null) msg['location'] = location;
    msg['timestamp'] = DateTime.now().toIso8601String();
    messages.add(msg);
    notifyListeners();

    // Fire-and-forget: persist to background isolate (~microseconds)
    _persistence.saveMessage(msg);
  }

  // Priority 1 — EXTREME DANGER
  static const _extremeDangerKeywords = [
    'danger', 'help me', 'save me', 'emergency', 'dying', 'trapped',
    'life threatening', 'critical', 'fire', 'explosion', 'building collapse',
    'drowning', 'heart attack', 'cannot breathe', "can't breathe", 'cant breathe',
    'bleeding heavily', 'unconscious', 'earthquake damage', 'landslide',
    'flood inside house', 'terrorist attack',
  ];

  // Priority 2 — HIGH RISK
  static const _highRiskKeywords = [
    'risk', 'warning', 'unsafe', 'gas leak', 'smoke', 'short circuit',
    'heavy flooding', 'strong tremor', 'panic', 'people injured',
    'missing person', 'power line down', 'storm damage', 'road blocked',
    'severe weather',
  ];

  // Priority 3 — INCIDENT / ACCIDENT
  static const _incidentKeywords = [
    'accident', 'crash', 'injured', 'ambulance needed', 'vehicle overturned',
    'bike fall', 'hit and run', 'workplace injury', 'rescue needed',
    'stuck in elevator',
  ];

  // Priority 4 — ASSISTANCE / CONCERN
  static const _assistanceKeywords = [
    'need help', 'stranded', 'lost', 'no food', 'no water', 'shelter needed',
    'medical help', 'evacuation', 'supply shortage', 'request support',
  ];

  // Priority 5 — NORMAL / LOW (default when no keywords match)

  static String classifyPriority(String text) {
    final lower = text.toLowerCase();
    for (final kw in _extremeDangerKeywords) {
      if (lower.contains(kw)) return 'extreme_danger';
    }
    for (final kw in _highRiskKeywords) {
      if (lower.contains(kw)) return 'high_risk';
    }
    for (final kw in _incidentKeywords) {
      if (lower.contains(kw)) return 'incident';
    }
    for (final kw in _assistanceKeywords) {
      if (lower.contains(kw)) return 'assistance';
    }
    return 'normal';
  }
}
