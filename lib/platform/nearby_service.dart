import 'dart:async';
import 'dart:typed_data';
import 'package:nearby_connections/nearby_connections.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:location/location.dart' as loc;
import '../services/mesh_service.dart';

class NearbyService implements MeshTransport {
  final Strategy strategy = Strategy.P2P_CLUSTER;
  final String serviceId = "com.example.mesh_chat";
  
  late Function(List<int>) onDataReceived;
  
  // Callback for connection count changes
  Function(int)? onConnectionCountChanged;

  final List<String> _connectedEndpoints = [];
  final Set<String> _pendingConnections = {};
  String? _userName;
  bool _isRunning = false;
  Timer? _burstTimer;
  
  int get connectedCount => _connectedEndpoints.length;

  Future<void> startMesh(String userName) async {
    _userName = userName;
    
    // Request all required permissions
    final statuses = await [
      Permission.bluetooth,
      Permission.bluetoothAdvertise,
      Permission.bluetoothConnect,
      Permission.bluetoothScan,
      Permission.location,
      Permission.nearbyWifiDevices,
    ].request();
    
    print("NEARBY: Permission statuses: $statuses");

    // Ensure location service is enabled (required for Bluetooth scanning)
    loc.Location location = loc.Location();
    bool isServiceEnabled = await location.serviceEnabled();
    if (!isServiceEnabled) {
      isServiceEnabled = await location.requestService();
      print("NEARBY: Location service enabled: $isServiceEnabled");
    }

    await _startNearbyServices(userName);
    _startInitialBurst();
  }

  Future<void> _startNearbyServices(String userName) async {
    if (_isRunning) {
      print("NEARBY: Already running, restarting...");
      await stopMesh();
    }

    _isRunning = true;

    // Start advertising (let others find us)
    try {
      await Nearby().stopAdvertising();
      final advResult = await Nearby().startAdvertising(
        userName,
        strategy,
        onConnectionInitiated: _onConnectionInitiated,
        onConnectionResult: _onConnectionResult,
        onDisconnected: _onDisconnected,
        serviceId: serviceId,
      );
      print("NEARBY: Advertising started: $advResult");
    } catch (e) {
      print("NEARBY: Advertising Error: $e");
    }

    // Start discovery (find others)
    try {
      await Nearby().stopDiscovery();
      final discResult = await Nearby().startDiscovery(
        userName,
        strategy,
        onEndpointFound: _onEndpointFound,
        onEndpointLost: _onEndpointLost,
        serviceId: serviceId,
      );
      print("NEARBY: Discovery started: $discResult");
    } catch (e) {
      print("NEARBY: Discovery Error: $e");
    }
  }

  // Burst refresh — 3 cycles × 5s = 15s total
  // Stays within Android's 5-scans-per-30-seconds throttle limit
  void _startInitialBurst() {
    _burstTimer?.cancel();
    int burstCount = 0;
    const maxBursts = 2; // initial + 2 bursts = 3 cycles total

    _burstTimer = Timer.periodic(const Duration(seconds: 5), (timer) async {
      burstCount++;
      if (!_isRunning || burstCount > maxBursts) {
        timer.cancel();
        print("NEARBY: Initial burst complete ($burstCount cycles)");
        return;
      }

      print("NEARBY: Burst cycle $burstCount — refreshing advertising + discovery");

      // Refresh advertising
      try {
        await Nearby().stopAdvertising();
        await Nearby().startAdvertising(
          _userName ?? "user",
          strategy,
          onConnectionInitiated: _onConnectionInitiated,
          onConnectionResult: _onConnectionResult,
          onDisconnected: _onDisconnected,
          serviceId: serviceId,
        );
      } catch (e) {
        print("NEARBY: Burst advertising error: $e");
      }

      // Refresh discovery
      try {
        await Nearby().stopDiscovery();
        await Nearby().startDiscovery(
          _userName ?? "user",
          strategy,
          onEndpointFound: _onEndpointFound,
          onEndpointLost: _onEndpointLost,
          serviceId: serviceId,
        );
      } catch (e) {
        print("NEARBY: Burst discovery error: $e");
      }
    });
  }

  void _onEndpointFound(String id, String name, String serviceId) {
    print("NEARBY: Endpoint found: $id ($name)");
    
    // Avoid duplicate connection requests
    if (_connectedEndpoints.contains(id) || _pendingConnections.contains(id)) {
      print("NEARBY: Already connected/pending to $id, skipping");
      return;
    }
    
    _pendingConnections.add(id);
    
    Nearby().requestConnection(
      _userName ?? "user",
      id,
      onConnectionInitiated: _onConnectionInitiated,
      onConnectionResult: _onConnectionResult,
      onDisconnected: _onDisconnected,
    ).then((_) {
      print("NEARBY: Connection requested to $id");
    }).catchError((e) {
      print("NEARBY: Connection request failed to $id: $e");
      _pendingConnections.remove(id);
    });
  }

  void _onEndpointLost(String? id) {
    print("NEARBY: Endpoint lost: $id");
    if (id != null) {
      _pendingConnections.remove(id);
    }
  }

  void _onConnectionResult(String id, Status status) {
    print("NEARBY: Connection result for $id: $status");
    _pendingConnections.remove(id);
    
    if (status == Status.CONNECTED) {
      if (!_connectedEndpoints.contains(id)) {
        _connectedEndpoints.add(id);
        _notifyConnectionChange();
        print("NEARBY: Connected to $id. Total connections: ${_connectedEndpoints.length}");
      }
    } else if (status == Status.REJECTED) {
      print("NEARBY: Connection rejected by $id");
    } else if (status == Status.ERROR) {
      print("NEARBY: Connection error with $id");
    }
  }

  void _onDisconnected(String id) {
    print("NEARBY: Disconnected from $id");
    _connectedEndpoints.remove(id);
    _pendingConnections.remove(id);
    _notifyConnectionChange();
    print("NEARBY: Remaining connections: ${_connectedEndpoints.length}");
  }

  void _notifyConnectionChange() {
    onConnectionCountChanged?.call(_connectedEndpoints.length);
  }

  Future<void> stopMesh() async {
    _isRunning = false;
    _burstTimer?.cancel();
    try {
      await Nearby().stopAdvertising();
      await Nearby().stopDiscovery();
      await Nearby().stopAllEndpoints();
      _connectedEndpoints.clear();
      _pendingConnections.clear();
      _notifyConnectionChange();
      print("NEARBY: Stopped all services");
    } catch (e) {
      print("NEARBY: Error stopping: $e");
    }
  }

  Future<void> restartMesh() async {
    if (_userName != null) {
      print("NEARBY: Restarting mesh...");
      _burstTimer?.cancel();
      await _startNearbyServices(_userName!);
      _startInitialBurst();
    }
  }

  void _onConnectionInitiated(String id, ConnectionInfo info) {
    Nearby().acceptConnection(
      id,
      onPayLoadRecieved: (endpointId, payload) {
        if (payload.type == PayloadType.BYTES) {
          onDataReceived(payload.bytes!);
        }
      },
    );
  }

  @override
  void broadcastPacket(List<int> bytes) {
    for (String endpointId in _connectedEndpoints) {
      Nearby().sendBytesPayload(endpointId, Uint8List.fromList(bytes));
    }
  }
}
