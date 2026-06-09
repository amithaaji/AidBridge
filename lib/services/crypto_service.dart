import 'dart:convert';
import 'package:cryptography/cryptography.dart';

class CryptoService {
  final _x25519 = X25519();
  final _algorithm = Xchacha20.poly1305Aead();

  // Generate a new key pair
  Future<SimpleKeyPair> generateKeyPair() async {
    return await _x25519.newKeyPair();
  }

  // Helper to convert key to string for storage
  Future<String> keyToString(SimpleKeyPair keyPair) async {
    final publicKey = await keyPair.extractPublicKey();
    return base64Encode(publicKey.bytes);
  }

  // Extract private key bytes for secure storage
  Future<String> privateKeyToString(SimpleKeyPair keyPair) async {
    final privateKey = await keyPair.extractPrivateKeyBytes();
    return base64Encode(privateKey);
  }

  // Restore key pair from stored strings
  Future<SimpleKeyPair> restoreKeyPair(String pubBase64, String privBase64) async {
    final pubBytes = base64Decode(pubBase64);
    final privBytes = base64Decode(privBase64);
    
    return SimpleKeyPairData(
      privBytes,
      publicKey: SimplePublicKey(pubBytes, type: KeyPairType.x25519),
      type: KeyPairType.x25519,
    );
  }

  // Encrypt message for a specific recipient
  Future<String> encryptMessage({
    required String message,
    required String recipientPublicKeyBase64,
    required SimpleKeyPair myPrivateKey,
  }) async {
    final recipientPublicKey = SimplePublicKey(
      base64Decode(recipientPublicKeyBase64),
      type: KeyPairType.x25519,
    );

    // Derive shared secret
    final sharedSecret = await _x25519.sharedSecretKey(
      keyPair: myPrivateKey,
      remotePublicKey: recipientPublicKey,
    );

    // Encrypt
    final secretBox = await _algorithm.encrypt(
      utf8.encode(message),
      secretKey: sharedSecret,
    );

    // Return combined nonce + ciphertext
    return base64Encode(secretBox.concatenation());
  }

  // Decrypt message using my private key and sender's public key
  Future<String?> decryptMessage({
    required String encryptedDataBoxBase64,
    required String senderPublicKeyBase64,
    required SimpleKeyPair myPrivateKey,
  }) async {
    try {
      final senderPublicKey = SimplePublicKey(
        base64Decode(senderPublicKeyBase64),
        type: KeyPairType.x25519,
      );

      final sharedSecret = await _x25519.sharedSecretKey(
        keyPair: myPrivateKey,
        remotePublicKey: senderPublicKey,
      );

      final boxData = base64Decode(encryptedDataBoxBase64);
      final secretBox = SecretBox.fromConcatenation(
        boxData,
        nonceLength: _algorithm.nonceLength,
        macLength: _algorithm.macAlgorithm.macLength,
      );

      final decryptedBytes = await _algorithm.decrypt(
        secretBox,
        secretKey: sharedSecret,
      );

      return utf8.decode(decryptedBytes);
    } catch (e) {
      print("Decryption failed: $e");
      return null;
    }
  }
}
