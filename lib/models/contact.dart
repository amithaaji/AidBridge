class Contact {
  final String id;
  final String userId;
  final String publicKey;
  final String? displayName;
  final DateTime createdAt;

  Contact({
    required this.id,
    required this.userId,
    required this.publicKey,
    this.displayName,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
    'id': id,
    'userId': userId,
    'publicKey': publicKey,
    'displayName': displayName,
    'createdAt': createdAt.toIso8601String(),
  };

  factory Contact.fromJson(Map<String, dynamic> json) => Contact(
    id: json['id'],
    userId: json['userId'],
    publicKey: json['publicKey'],
    displayName: json['displayName'],
    createdAt: DateTime.parse(json['createdAt']),
  );

  String get shortId => userId.length > 8 ? '${userId.substring(0, 8)}...' : userId;
  String get label => displayName ?? shortId;
}
