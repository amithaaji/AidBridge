import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../models/contact.dart';
import '../services/app_state.dart';

class ContactsScreen extends StatefulWidget {
  final Function(Contact) onContactSelected;

  const ContactsScreen({Key? key, required this.onContactSelected}) : super(key: key);

  @override
  _ContactsScreenState createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  List<Contact> _contacts = [];
  bool _isLoading = true;
  
  // Guard to prevent duplicate QR scan handling
  bool _isProcessingQr = false;
  String? _lastProcessedQrUserId;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _loadContacts();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadContacts() async {
    final state = Provider.of<AppState>(context, listen: false);
    final contacts = await state.storage.getContacts();
    setState(() {
      _contacts = contacts;
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Select Recipient'),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(icon: Icon(Icons.contacts), text: 'Contacts'),
            Tab(icon: Icon(Icons.edit), text: 'Manual'),
            Tab(icon: Icon(Icons.qr_code_scanner), text: 'Scan QR'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildContactsList(),
          _buildManualEntry(),
          _buildQrScanner(),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showAddContactDialog(),
        child: const Icon(Icons.person_add),
      ),
    );
  }

  Widget _buildContactsList() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_contacts.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.person_off, size: 64, color: Colors.grey[600]),
            const SizedBox(height: 16),
            Text(
              'No contacts yet',
              style: TextStyle(fontSize: 18, color: Colors.grey[600]),
            ),
            const SizedBox(height: 8),
            Text(
              'Add a contact manually or scan a QR code',
              style: TextStyle(color: Colors.grey[500]),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      itemCount: _contacts.length,
      itemBuilder: (context, index) {
        final contact = _contacts[index];
        return ListTile(
          leading: CircleAvatar(
            child: Text(contact.label[0].toUpperCase()),
          ),
          title: Text(contact.label),
          subtitle: Text(contact.shortId),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: const Icon(Icons.edit, color: Colors.blue),
                tooltip: 'Edit Name',
                onPressed: () => _showEditNameDialog(contact),
              ),
              IconButton(
                icon: const Icon(Icons.delete, color: Colors.red),
                tooltip: 'Delete',
                onPressed: () => _deleteContact(contact),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
          onTap: () {
            widget.onContactSelected(contact);
            Navigator.pop(context);
          },
        );
      },
    );
  }

  Widget _buildManualEntry() {
    final userIdController = TextEditingController();
    final publicKeyController = TextEditingController();
    final displayNameController = TextEditingController();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Enter Recipient Details',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            'Get the User ID and Public Key from the recipient (they can share via QR code or copy/paste).',
            style: TextStyle(color: Colors.grey[400]),
          ),
          const SizedBox(height: 24),
          TextField(
            controller: userIdController,
            decoration: const InputDecoration(
              labelText: 'User ID *',
              hintText: 'Paste recipient\'s User ID',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.person),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: publicKeyController,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Public Key *',
              hintText: 'Paste recipient\'s Public Key',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.key),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: displayNameController,
            decoration: const InputDecoration(
              labelText: 'Display Name (optional)',
              hintText: 'Give this contact a name',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.label),
            ),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    if (userIdController.text.isEmpty || publicKeyController.text.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('User ID and Public Key are required')),
                      );
                      return;
                    }
                    await _saveAndSelectContact(
                      userIdController.text.trim(),
                      publicKeyController.text.trim(),
                      displayNameController.text.trim().isEmpty 
                          ? null 
                          : displayNameController.text.trim(),
                      saveToContacts: true,
                    );
                  },
                  icon: const Icon(Icons.save),
                  label: const Text('Save & Select'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () async {
                    if (userIdController.text.isEmpty || publicKeyController.text.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('User ID and Public Key are required')),
                      );
                      return;
                    }
                    await _saveAndSelectContact(
                      userIdController.text.trim(),
                      publicKeyController.text.trim(),
                      displayNameController.text.trim().isEmpty 
                          ? null 
                          : displayNameController.text.trim(),
                      saveToContacts: false,
                    );
                  },
                  icon: const Icon(Icons.send),
                  label: const Text('Use Once'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildQrScanner() {
    return Column(
      children: [
        Expanded(
          flex: 2,
          child: MobileScanner(
            onDetect: (capture) {
              final List<Barcode> barcodes = capture.barcodes;
              for (final barcode in barcodes) {
                if (barcode.rawValue != null) {
                  _handleQrCode(barcode.rawValue!);
                  break;
                }
              }
            },
          ),
        ),
        Container(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              const Text(
                'Scan Contact QR Code',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                'Ask the recipient to show their QR code from their profile.',
                style: TextStyle(color: Colors.grey[400]),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _handleQrCode(String data) async {
    // Guard against duplicate processing
    if (_isProcessingQr) return;
    
    try {
      final parts = data.split('|');
      if (parts.length >= 2) {
        final userId = parts[0];
        final publicKey = parts[1];

        // Skip if we just processed this userId
        if (_lastProcessedQrUserId == userId) return;
        
        _isProcessingQr = true;
        _lastProcessedQrUserId = userId;

        // Check if contact already exists
        final state = Provider.of<AppState>(context, listen: false);
        final existingContact = await state.storage.getContactByUserId(userId);
        
        if (existingContact != null) {
          // Contact exists - just select it
          widget.onContactSelected(existingContact);
          if (mounted && Navigator.canPop(context)) {
            Navigator.pop(context);
          }
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Selected existing contact: ${existingContact.label}')),
            );
          }
          _isProcessingQr = false;
          return;
        }

        // New contact - prompt for display name
        _showNamePromptDialog(userId, publicKey);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Invalid QR code format')),
        );
      }
    } catch (e) {
      _isProcessingQr = false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error parsing QR code: $e')),
      );
    }
  }

  void _showNamePromptDialog(String userId, String publicKey) {
    final nameController = TextEditingController();
    
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Enter a name for this user'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'User ID: ${userId.length > 8 ? '${userId.substring(0, 8)}...' : userId}',
              style: TextStyle(fontSize: 12, color: Colors.grey[400]),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: nameController,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Display Name',
                hintText: 'e.g., John, Mom, Team Lead',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.person),
              ),
              textCapitalization: TextCapitalization.words,
              onSubmitted: (_) {
                Navigator.pop(ctx);
                _saveFromNameDialog(userId, publicKey, nameController.text);
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _saveFromNameDialog(userId, publicKey, null);
            },
            child: const Text('Skip'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              _saveFromNameDialog(userId, publicKey, nameController.text);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _saveFromNameDialog(String userId, String publicKey, String? enteredName) async {
    final displayName = (enteredName != null && enteredName.trim().isNotEmpty) 
        ? enteredName.trim() 
        : null;
    
    final state = Provider.of<AppState>(context, listen: false);
    
    // Save to contacts
    await state.storage.addContact(
      userId: userId,
      publicKey: publicKey,
      displayName: displayName,
    );
    
    // Create contact object for selection
    final contact = Contact(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      userId: userId,
      publicKey: publicKey,
      displayName: displayName,
    );
    
    // Refresh contacts list
    await _loadContacts();
    
    // Select the contact and close screen
    widget.onContactSelected(contact);
    
    // Reset processing flag
    _isProcessingQr = false;
    
    if (mounted && Navigator.canPop(context)) {
      Navigator.pop(context);
    }
  }

  Future<void> _saveAndSelectContact(
    String userId,
    String publicKey,
    String? displayName, {
    required bool saveToContacts,
  }) async {
    final state = Provider.of<AppState>(context, listen: false);
    
    final contact = Contact(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      userId: userId,
      publicKey: publicKey,
      displayName: displayName,
    );

    if (saveToContacts) {
      await state.storage.addContact(
        userId: userId,
        publicKey: publicKey,
        displayName: displayName,
      );
      await _loadContacts();
    }

    widget.onContactSelected(contact);
    Navigator.pop(context);
  }

  Future<void> _deleteContact(Contact contact) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Contact'),
        content: Text('Are you sure you want to delete ${contact.label}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      final state = Provider.of<AppState>(context, listen: false);
      await state.storage.deleteContact(contact.id);
      await _loadContacts();
    }
  }

  void _showEditNameDialog(Contact contact) {
    final nameController = TextEditingController(text: contact.displayName ?? '');
    
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(contact.displayName != null ? 'Edit Name' : 'Add Name'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'User ID: ${contact.shortId}',
              style: TextStyle(fontSize: 12, color: Colors.grey[400]),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: nameController,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Display Name',
                hintText: 'e.g., John, Mom, Team Lead',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.person),
              ),
              textCapitalization: TextCapitalization.words,
              onSubmitted: (_) {
                Navigator.pop(ctx);
                _updateContactName(contact, nameController.text);
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          if (contact.displayName != null)
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                _updateContactName(contact, null);
              },
              child: const Text('Clear Name', style: TextStyle(color: Colors.orange)),
            ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              _updateContactName(contact, nameController.text);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<void> _updateContactName(Contact contact, String? newName) async {
    final displayName = (newName != null && newName.trim().isNotEmpty) 
        ? newName.trim() 
        : null;
    
    final state = Provider.of<AppState>(context, listen: false);
    
    // Create updated contact
    final updatedContact = Contact(
      id: contact.id,
      userId: contact.userId,
      publicKey: contact.publicKey,
      displayName: displayName,
      createdAt: contact.createdAt,
    );
    
    await state.storage.saveContact(updatedContact);
    await _loadContacts();
    
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(displayName != null 
            ? 'Name updated to "$displayName"' 
            : 'Name cleared')),
      );
    }
  }

  void _showAddContactDialog() {
    _tabController.animateTo(1);
  }
}
