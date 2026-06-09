import 'package:location/location.dart';

/// Lazy, cached location provider.
/// Fetches location ONCE after discovery is active, then reuses cached value.
/// Never blocks discovery or mesh startup.
class LocationService {
  final Location _location = Location();
  String? _cachedLocation;
  bool _fetching = false;

  /// Returns cached "lat, lng" string, or null if not yet available.
  String? get cachedLocation => _cachedLocation;

  /// Call this AFTER discovery is started and stable.
  /// Ensures location service is enabled, permissions granted, then caches location.
  /// Non-blocking — fires and forgets.
  void fetchAfterDiscovery() {
    if (_cachedLocation != null || _fetching) return;
    _fetching = true;

    _ensureAndFetch().then((loc) {
      if (loc != null) {
        _cachedLocation = '${loc.latitude}, ${loc.longitude}';
        print('LOCATION: Cached location: $_cachedLocation');
      } else {
        print('LOCATION: Could not get location');
      }
      _fetching = false;
    }).catchError((e) {
      print('LOCATION: Error fetching location: $e');
      _fetching = false;
    });
  }

  /// Force a re-fetch (e.g. user enables location later).
  void retryFetch() {
    _cachedLocation = null;
    _fetching = false;
    fetchAfterDiscovery();
  }

  Future<LocationData?> _ensureAndFetch() async {
    try {
      // 1. Check if location service is enabled; if not, request it
      bool serviceEnabled = await _location.serviceEnabled();
      if (!serviceEnabled) {
        print('LOCATION: Service not enabled, requesting...');
        serviceEnabled = await _location.requestService();
        if (!serviceEnabled) {
          print('LOCATION: User denied enabling location service');
          return null;
        }
      }

      // 2. Check permission; if not granted, request it
      PermissionStatus permission = await _location.hasPermission();
      if (permission == PermissionStatus.denied) {
        print('LOCATION: Permission denied, requesting...');
        permission = await _location.requestPermission();
        if (permission != PermissionStatus.granted &&
            permission != PermissionStatus.grantedLimited) {
          print('LOCATION: Permission not granted: $permission');
          return null;
        }
      }

      if (permission == PermissionStatus.deniedForever) {
        print('LOCATION: Permission permanently denied');
        return null;
      }

      // 3. Get location
      print('LOCATION: Fetching current location...');
      final data = await _location.getLocation();
      print('LOCATION: Got location: ${data.latitude}, ${data.longitude}');
      return data;
    } catch (e) {
      print('LOCATION: _ensureAndFetch failed: $e');
      return null;
    }
  }
}
