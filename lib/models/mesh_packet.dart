import 'package:uuid/uuid.dart';

enum PacketType {
  message,
  discovery,
}

class MeshPacket {
  final PacketType type;
  final String messageId;
  final String senderUserId;
  final String? destinationUserId;
  final String? encryptedPayload;
  final String senderPublicKey; // Needed for decryption at destination
  int ttl;

  MeshPacket({
    required this.type,
    required this.messageId,
    required this.senderUserId,
    this.destinationUserId,
    this.encryptedPayload,
    required this.senderPublicKey,
    this.ttl = 5,
  });

  Map<String, dynamic> toJson() => {
    'type': type.name,
    'messageId': messageId,
    'senderUserId': senderUserId,
    'destinationUserId': destinationUserId,
    'encryptedPayload': encryptedPayload,
    'senderPublicKey': senderPublicKey,
    'ttl': ttl,
  };

  factory MeshPacket.fromJson(Map<String, dynamic> json) => MeshPacket(
    type: PacketType.values.byName(json['type'] ?? 'message'),
    messageId: json['messageId'],
    senderUserId: json['senderUserId'],
    destinationUserId: json['destinationUserId'],
    encryptedPayload: json['encryptedPayload'],
    senderPublicKey: json['senderPublicKey'],
    ttl: json['ttl'] ?? 5,
  );

  static MeshPacket createMessage({
    required String senderId,
    required String destId,
    required String payload,
    required String senderPub,
  }) {
    return MeshPacket(
      type: PacketType.message,
      messageId: const Uuid().v4(),
      senderUserId: senderId,
      destinationUserId: destId,
      encryptedPayload: payload,
      senderPublicKey: senderPub,
    );
  }

  static MeshPacket createDiscovery({
    required String senderId,
    required String senderPub,
  }) {
    return MeshPacket(
      type: PacketType.discovery,
      messageId: const Uuid().v4(),
      senderUserId: senderId,
      senderPublicKey: senderPub,
    );
  }
}
