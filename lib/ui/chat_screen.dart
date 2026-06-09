import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/contact.dart';
import '../services/app_state.dart';
import 'contacts_screen.dart';
import 'my_profile_screen.dart';

class ChatScreen extends StatefulWidget {
  @override
  _ChatScreenState createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _messageController = TextEditingController();
  bool _attachLocation = false;

  @override
  Widget build(BuildContext context) {
    final state = Provider.of<AppState>(context);
    final recipient = state.activeRecipient;

    return Scaffold(
      appBar: AppBar(
        title: const Text("Mesh Messenger"),
        actions: [
          IconButton(
            icon: const Icon(Icons.qr_code),
            tooltip: 'My Profile / QR Code',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const MyProfileScreen()),
              );
            },
          ),
          IconButton(
            icon: Icon(state.isMeshStarted ? Icons.wifi : Icons.wifi_off),
            onPressed: () => state.startMesh(),
            color: state.isMeshStarted ? Colors.green : Colors.red,
            tooltip: state.isMeshStarted ? 'Mesh Active' : 'Start Mesh',
          )
        ],
      ),
      body: Column(
        children: [
          if (state.isMeshStarted)
            _buildMeshStatusBar(state),
          _buildRecipientSelector(state, recipient),
          Expanded(child: _buildMessageList(state)),
          _buildMessageInput(state, recipient),
        ],
      ),
    );
  }

  Widget _buildMeshStatusBar(AppState state) {
    final peerCount = state.connectedRelayCount;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: peerCount > 0 ? Colors.green.withOpacity(0.1) : Colors.blue.withOpacity(0.1),
      child: Row(
        children: [
          if (peerCount == 0)
            SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.blue),
            )
          else
            Icon(Icons.bluetooth_connected, size: 16, color: Colors.green),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  peerCount > 0
                      ? "Connected - $peerCount relay node${peerCount == 1 ? '' : 's'} nearby"
                      : "Scanning for nearby devices...",
                  style: TextStyle(
                    fontSize: 12, 
                    color: peerCount > 0 ? Colors.green : Colors.blue,
                  ),
                ),
                Text(
                  "My ID: ${state.userId?.substring(0, 10)}...",
                  style: TextStyle(fontSize: 10, color: Colors.grey[500]),
                ),
              ],
            ),
          ),
          if (peerCount == 0)
            TextButton(
              onPressed: () => state.nearby.restartMesh(),
              child: const Text('Retry', style: TextStyle(fontSize: 12)),
            ),
        ],
      ),
    );
  }

  Widget _buildRecipientSelector(AppState state, Contact? recipient) {
    return InkWell(
      onTap: () => _openContactSelector(state),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: recipient != null 
              ? Colors.green.withOpacity(0.1) 
              : Colors.orange.withOpacity(0.1),
          border: Border(
            bottom: BorderSide(
              color: recipient != null ? Colors.green : Colors.orange,
              width: 2,
            ),
          ),
        ),
        child: Row(
          children: [
            Icon(
              recipient != null ? Icons.check_circle : Icons.person_add,
              color: recipient != null ? Colors.green : Colors.orange,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    recipient != null ? 'TO:' : 'SELECT RECIPIENT',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: recipient != null ? Colors.green : Colors.orange,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    recipient?.label ?? 'Tap to choose who receives your message',
                    style: TextStyle(
                      fontSize: recipient != null ? 16 : 14,
                      fontWeight: recipient != null ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                  if (recipient != null)
                    Text(
                      'ID: ${recipient.shortId}',
                      style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                    ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right,
              color: recipient != null ? Colors.green : Colors.orange,
            ),
          ],
        ),
      ),
    );
  }

  void _openContactSelector(AppState state) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ContactsScreen(
          onContactSelected: (contact) {
            state.setActiveRecipient(contact);
          },
        ),
      ),
    );
  }

  Widget _buildMessageList(AppState state) {
    if (state.messages.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.chat_bubble_outline, size: 64, color: Colors.grey[700]),
            const SizedBox(height: 16),
            Text(
              'No messages yet',
              style: TextStyle(fontSize: 18, color: Colors.grey[600]),
            ),
            const SizedBox(height: 8),
            Text(
              '1. Select a recipient above\n2. Type your message\n3. Messages route through the mesh',
              style: TextStyle(color: Colors.grey[500]),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      itemCount: state.messages.length,
      itemBuilder: (context, index) {
        final msg = state.messages[index];
        final isMe = msg['sender'] == 'Me';
        return Container(
          alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.75,
            ),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isMe ? Colors.blue : Colors.grey[800],
              borderRadius: BorderRadius.circular(16),
            ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                    Text(msg['text']!, style: const TextStyle(fontSize: 16)),
                    const SizedBox(height: 4),
                    _buildPriorityBadge(msg['priority']),
                      if (msg['location'] != null)
                        Container(
                          margin: const EdgeInsets.only(top: 6, bottom: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.teal.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.teal.withOpacity(0.4), width: 1),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.location_on, size: 14, color: Colors.tealAccent),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  '${msg['location']}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.tealAccent,
                                    letterSpacing: 0.3,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    isMe 
                      ? Text(
                          'Sent to ${msg['recipientName'] ?? 'unknown'}',
                          style: TextStyle(fontSize: 10, color: Colors.grey[400]),
                        )
                      : _buildSenderLabel(state, msg['sender']!),
                ],
              ),
          ),
        );
      },
    );
  }

  Widget _buildPriorityBadge(String? priority) {
    if (priority == null || priority == 'normal') return const SizedBox.shrink();

    String label;
    Color color;
    switch (priority) {
      case 'extreme_danger':
        label = '\u{1F534} EXTREME DANGER';
        color = Colors.red;
        break;
      case 'high_risk':
        label = '\u{1F7E0} HIGH RISK';
        color = Colors.orange;
        break;
      case 'incident':
        label = '\u{1F691} INCIDENT';
        color = Colors.amber.shade700;
        break;
      case 'assistance':
        label = '\u{26A1} ASSISTANCE';
        color = Colors.yellow.shade800;
        break;
      default:
        return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
      ),
    );
  }

  Widget _buildSenderLabel(AppState state, String senderId) {
    return FutureBuilder<String>(
      future: _resolveDisplayName(state, senderId),
      builder: (context, snapshot) {
        final displayName = snapshot.data ?? senderId;
        final shortId = senderId.length > 8 ? '${senderId.substring(0, 8)}...' : senderId;
        
        // If we have a display name different from userId, show both
        if (displayName != senderId) {
          return Text(
            'From: $displayName',
            style: TextStyle(fontSize: 10, color: Colors.grey[400]),
          );
        }
        
        // Fallback to showing shortened userId
        return Text(
          'From: $shortId',
          style: TextStyle(fontSize: 10, color: Colors.grey[400]),
        );
      },
    );
  }

  Future<String> _resolveDisplayName(AppState state, String userId) async {
    final contact = await state.storage.getContactByUserId(userId);
    return contact?.displayName ?? userId;
  }

  Widget _buildMessageInput(AppState state, Contact? recipient) {
    final canSend = recipient != null && state.isMeshStarted;
    final hasLocation = state.locationService.cachedLocation != null;
    
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.grey[900],
        border: Border(top: BorderSide(color: Colors.grey[800]!)),
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Location toggle row
            if (canSend)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () {
                        if (!hasLocation) {
                          // Try to fetch location if not cached yet
                          state.locationService.retryFetch();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Fetching location... try again in a moment'),
                              duration: Duration(seconds: 2),
                            ),
                          );
                          return;
                        }
                        setState(() {
                          _attachLocation = !_attachLocation;
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: _attachLocation && hasLocation
                              ? Colors.green.withOpacity(0.2)
                              : Colors.grey[800],
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: _attachLocation && hasLocation
                                ? Colors.green
                                : Colors.grey[600]!,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _attachLocation && hasLocation
                                  ? Icons.location_on
                                  : Icons.location_off,
                              size: 16,
                              color: _attachLocation && hasLocation
                                  ? Colors.green
                                  : Colors.grey[400],
                            ),
                            const SizedBox(width: 4),
                            Text(
                              _attachLocation && hasLocation
                                  ? 'Location ON'
                                  : 'Location OFF',
                              style: TextStyle(
                                fontSize: 11,
                                color: _attachLocation && hasLocation
                                    ? Colors.green
                                    : Colors.grey[400],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_attachLocation && hasLocation)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(
                          state.locationService.cachedLocation!,
                          style: TextStyle(fontSize: 10, color: Colors.grey[500]),
                        ),
                      ),
                  ],
                ),
              ),
            // Message input row
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _messageController,
                    enabled: canSend,
                    decoration: InputDecoration(
                      hintText: canSend 
                          ? 'Type a message to ${recipient!.label}...'
                          : recipient == null 
                              ? 'Select a recipient first'
                              : 'Start mesh to send messages',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide.none,
                      ),
                      filled: true,
                      fillColor: Colors.grey[800],
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.send),
                  color: canSend ? Colors.blue : Colors.grey,
                  onPressed: canSend ? () => _sendMessage(state, recipient!) : null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _sendMessage(AppState state, Contact recipient) {
    final text = _messageController.text.trim();
    
    if (text.isEmpty) return;

    // Attach location only if toggle is ON and cached location exists
    final String? location = _attachLocation
        ? state.locationService.cachedLocation
        : null;

    // Encode text + optional location into JSON payload for encryption
    final payload = jsonEncode({
      't': text,
      if (location != null) 'l': location,
    });

    state.mesh.sendSecureMessage(
      recipient.userId,
      recipient.publicKey,
      payload,
    );
    final priority = AppState.classifyPriority(text);
    state.addMessage("Me", text, recipientName: recipient.label, priority: priority, location: location);
    _messageController.clear();

    // Reset toggle after sending
    setState(() {
      _attachLocation = false;
    });
  }
}
