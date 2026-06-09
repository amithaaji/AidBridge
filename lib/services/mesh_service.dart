import 'dart:async';
import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import '../models/mesh_packet.dart';
import '../storage/storage_service.dart';
import 'crypto_service.dart';

abstract class MeshTransport {
  void broadcastPacket(List<int> bytes);
}

class MeshService {
  final StorageService _storage;
  final CryptoService _crypto;
  final MeshTransport _transport;
  
  String? _localUserId;
  SimpleKeyPair? _myKeyPair;
  Timer? _discoveryTimer;
  Timer? _burstTimer;

  // Track discovered users: UserId -> PublicKey
  final Map<String, String> _discoveredUsers = {};
  final _discoveredUsersController = StreamController<Map<String, String>>.broadcast();
  Stream<Map<String, String>> get discoveredUsersStream => _discoveredUsersController.stream;
  Map<String, String> get discoveredUsers => Map.unmodifiable(_discoveredUsers);

  final _decryptedController = StreamController<Map<String, String>>.broadcast();
  Stream<Map<String, String>> get decryptedMessages => _decryptedController.stream;

  MeshService(this._storage, this._crypto, this._transport);

  // Initialize with local keys and ID
  Future<void> init(String userId, SimpleKeyPair keyPair) async {
    _localUserId = userId;
    _myKeyPair = keyPair;
    
    // Start periodic discovery
    _discoveryTimer?.cancel();
    _discoveryTimer = Timer.periodic(const Duration(seconds: 10), (_) => broadcastDiscovery());
    // Initial broadcast
    broadcastDiscovery();
    // Rapid presence burst for first 9 seconds
    _startDiscoveryBurst();
  }

  // Burst — 3 broadcasts × 3s = 9s total
  // Ensures peers discover this device quickly after init
  void _startDiscoveryBurst() {
    _burstTimer?.cancel();
    int burstCount = 0;
    const maxBursts = 2; // initial broadcast + 2 bursts = 3 total

    _burstTimer = Timer.periodic(const Duration(seconds: 3), (timer) {
      burstCount++;
      if (burstCount > maxBursts) {
        timer.cancel();
        print("MESH: Discovery burst complete ($burstCount cycles)");
        return;
      }
      print("MESH: Discovery burst cycle $burstCount");
      broadcastDiscovery();
    });
  }

  void dispose() {
    _discoveryTimer?.cancel();
    _burstTimer?.cancel();
    _discoveredUsersController.close();
    _decryptedController.close();
  }

  // BROADCAST: Let others know we exist
  Future<void> broadcastDiscovery() async {
    if (_localUserId == null || _myKeyPair == null) return;
    
    print("BROADCASTING DISCOVERY: $_localUserId");
    final myPubString = await _crypto.keyToString(_myKeyPair!);
    final packet = MeshPacket.createDiscovery(
      senderId: _localUserId!,
      senderPub: myPubString,
    );

    final bytes = utf8.encode(jsonEncode(packet.toJson()));
    _transport.broadcastPacket(bytes);
  }

  // SENDER: Create, encrypt and broadcast a message
  Future<void> sendSecureMessage(String destUserId, String destPublicKey, String text) async {
    if (_localUserId == null || _myKeyPair == null) return;

    final myPubString = await _crypto.keyToString(_myKeyPair!);
    
    // 1. Encrypt
    final encrypted = await _crypto.encryptMessage(
      message: text,
      recipientPublicKeyBase64: destPublicKey,
      myPrivateKey: _myKeyPair!,
    );

    // 2. Create Packet
    final packet = MeshPacket.createMessage(
      senderId: _localUserId!,
      destId: destUserId,
      payload: encrypted,
      senderPub: myPubString,
    );

    // 3. Broadcast
    final bytes = utf8.encode(jsonEncode(packet.toJson()));
    _transport.broadcastPacket(bytes);
    
    // 4. Mark as seen so we don't relay our own message
    await _storage.markMessageAsSeen(packet.messageId);
  }

  // RECEIVER/RELAY: Process incoming raw bytes
  Future<void> handleIncomingBytes(List<int> bytes) async {
    try {
      final json = jsonDecode(utf8.decode(bytes));
      final packet = MeshPacket.fromJson(json);

      // 1. Deduplication
      if (await _storage.isMessageSeen(packet.messageId)) return;
      await _storage.markMessageAsSeen(packet.messageId);

      // 2. Handle Packet Types
      if (packet.type == PacketType.discovery) {
        _handleDiscovery(packet);
      } else if (packet.type == PacketType.message) {
        _handleMessage(packet);
      }
    } catch (e) {
      print("Error processing packet: $e");
    }
  }

  void _handleDiscovery(MeshPacket packet) {
    if (packet.senderUserId == _localUserId) return;

    // Save/Update discovered user
    _discoveredUsers[packet.senderUserId] = packet.senderPublicKey;
    _discoveredUsersController.add(_discoveredUsers);
    
    // Relay discovery packet to help spread presence
    if (packet.ttl > 0) {
      packet.ttl -= 1;
      final relayBytes = utf8.encode(jsonEncode(packet.toJson()));
      _transport.broadcastPacket(relayBytes);
    }
  }

  Future<void> _handleMessage(MeshPacket packet) async {
    // Destination Check
    if (packet.destinationUserId == _localUserId) {
      // IT'S FOR ME! Decrypt.
      final decrypted = await _crypto.decryptMessage(
        encryptedDataBoxBase64: packet.encryptedPayload!,
        senderPublicKeyBase64: packet.senderPublicKey,
        myPrivateKey: _myKeyPair!,
      );
      
      if (decrypted != null) {
          _decryptedController.add({
            'sender': packet.senderUserId,
            'senderPublicKey': packet.senderPublicKey,
            'text': decrypted,
          });
        }
    } else {
      // NOT FOR ME. Relay if TTL allows.
      if (packet.ttl > 0) {
        packet.ttl -= 1;
        print("RELAYING MESSAGE: ${packet.messageId}");
        final relayBytes = utf8.encode(jsonEncode(packet.toJson()));
        _transport.broadcastPacket(relayBytes);
      }
    }
  }
}
