import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../models/contact.dart';

class StorageService {
  final _secureStorage = const FlutterSecureStorage();

  // ── In-memory seen IDs: O(1) lookup, ZERO disk I/O in hot relay path ──
  final Set<String> _seenIds = {};

  /// Populate from persistence isolate at startup (called once).
  void initSeenIds(Set<String> ids) {
    _seenIds.addAll(ids);
    print('STORAGE: Loaded ${ids.length} seen IDs into memory');
  }

  /// Expose for periodic flush to persistence isolate.
  Set<String> get seenIds => _seenIds;

  Future<void> saveKeyPair(String publicKey, String privateKey) async {
    await _secureStorage.write(key: 'public_key', value: publicKey);
    await _secureStorage.write(key: 'private_key', value: privateKey);
  }

  Future<String?> getPublicKey() async {
    return await _secureStorage.read(key: 'public_key');
  }

  Future<String?> getPrivateKey() async {
    return await _secureStorage.read(key: 'private_key');
  }

  /// O(1) in-memory lookup — no disk I/O.
  Future<bool> isMessageSeen(String messageId) async {
    return _seenIds.contains(messageId);
  }

  /// O(1) in-memory insert — no disk I/O.
  /// Capped at 1000 entries to bound memory usage.
  Future<void> markMessageAsSeen(String messageId) async {
    if (!_seenIds.contains(messageId)) {
      _seenIds.add(messageId);
      // Cap at 1000 to prevent unbounded growth
      if (_seenIds.length > 1000) {
        _seenIds.remove(_seenIds.first);
      }
    }
  }

  Future<List<Contact>> getContacts() async {
    final prefs = await SharedPreferences.getInstance();
    final contactsJson = prefs.getStringList('contacts') ?? [];
    return contactsJson
        .map((json) => Contact.fromJson(jsonDecode(json)))
        .toList();
  }

  Future<void> saveContact(Contact contact) async {
    final prefs = await SharedPreferences.getInstance();
    final contacts = await getContacts();
    
    final existingIndex = contacts.indexWhere((c) => c.userId == contact.userId);
    if (existingIndex >= 0) {
      contacts[existingIndex] = contact;
    } else {
      contacts.add(contact);
    }
    
    final contactsJson = contacts.map((c) => jsonEncode(c.toJson())).toList();
    await prefs.setStringList('contacts', contactsJson);
  }

  Future<void> addContact({
    required String userId,
    required String publicKey,
    String? displayName,
  }) async {
    final contact = Contact(
      id: const Uuid().v4(),
      userId: userId,
      publicKey: publicKey,
      displayName: displayName,
    );
    await saveContact(contact);
  }

  Future<void> deleteContact(String contactId) async {
    final prefs = await SharedPreferences.getInstance();
    final contacts = await getContacts();
    contacts.removeWhere((c) => c.id == contactId);
    final contactsJson = contacts.map((c) => jsonEncode(c.toJson())).toList();
    await prefs.setStringList('contacts', contactsJson);
  }

  Future<Contact?> getContactByUserId(String userId) async {
    final contacts = await getContacts();
    try {
      return contacts.firstWhere((c) => c.userId == userId);
    } catch (_) {
      return null;
    }
  }
}
