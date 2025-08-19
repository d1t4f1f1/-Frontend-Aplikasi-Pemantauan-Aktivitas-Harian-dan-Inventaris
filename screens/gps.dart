// Halaman GPS - Buat lihat lokasi semua karyawan di peta Google Maps
import 'package:cloud_firestore/cloud_firestore.dart'; // Buat akses Firestore
import 'package:firebase_auth/firebase_auth.dart'; // Buat auth user
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart'; // Buat ambil lokasi
import '../models/user_model.dart'; // Model user
import '../services/auth_service.dart'; // Service auth
import 'dart:async'; // Buat timer update lokasi
import 'drawer.dart'; // Drawer navigasi
import 'package:google_maps_flutter/google_maps_flutter.dart'; // Google Maps

class GPSPage extends StatefulWidget {
  const GPSPage({super.key});

  @override
  State<GPSPage> createState() => _GPSPageState();
}

class _GPSPageState extends State<GPSPage> with WidgetsBindingObserver {
  final AuthService _authService = AuthService(); // Service auth
  UserModel? currentUser; // Data user login
  bool isLoading = true; // Loading state
  bool hasAccess = false; // (Sudah tidak dipakai)
  Set<Marker> _googleMarkers = {}; // Kumpulan marker di peta

  Timer? _locationTimer; // Timer buat update lokasi
  final LatLng _initialCenter = const LatLng(-8.257818,  111.373558); // Titik tengah peta
  GoogleMapController? _mapController; // Controller untuk Google Maps

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this); // Biar bisa deteksi lifecycle
    _initialize(); // Mulai inisialisasi
    // Timer update lokasi tiap 15 detik
    _locationTimer = Timer.periodic(const Duration(seconds: 15), (timer) {
      if (mounted) {
        _updateMyLocation();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _setOfflineStatus(); // Set status offline kalau keluar
    _locationTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _setOfflineStatus(); // Kalau app di-pause, set offline
    }
  }

  // Inisialisasi: ambil user, update lokasi, dan mulai dengerin lokasi semua user
  Future<void> _initialize() async {
    try {
      final user = await _authService.getCurrentUserData();
      debugPrint("Login sebagai: ${user?.username}, role: ${user?.role}");

      if (user != null && mounted) {
        setState(() {
          currentUser = user;
        });

        await _updateMyLocation(); // Semua user update lokasi
        if (mounted) _listenToUsers(); // Semua role bisa lihat lokasi karyawan
      }
    } catch (e) {
      debugPrint('❌ Error getting user data: $e');
    } finally {
      if (mounted) {
        setState(() {
          isLoading = false;
        });
      }
    }
  }

  // Fungsi buat update lokasi user ke Firestore
  Future<void> _updateMyLocation() async {
    if (!mounted) return;
    
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        debugPrint("❌ GPS tidak aktif");
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.deniedForever ||
            permission == LocationPermission.denied) {
          debugPrint("❌ Izin lokasi ditolak");
          return;
        }
      }

      Position? position;
      bool fromCache = false;
      try {
        position = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high,
          timeLimit: const Duration(seconds: 15),
        );
        debugPrint("✅ Lokasi didapat dari GPS/Network langsung");
      } catch (e) {
        debugPrint("⚠️ Gagal getCurrentPosition: $e");
        // Kalau gagal, coba ambil last known position
        try {
          position = await Geolocator.getLastKnownPosition();
          fromCache = true;
          if (position != null) {
            final now = DateTime.now();
            final posTime = position.timestamp ?? now;
            // Kalau data udah lama banget, anggap ga valid
            if (now.difference(posTime).inMinutes > 5) {
              debugPrint("❌ LastKnownPosition terlalu lama");
              position = null;
            } else {
              debugPrint("⚠️ Lokasi didapat dari cache/last known position");
            }
          }
        } catch (cacheError) {
          debugPrint("❌ Gagal get last known position: $cacheError");
          position = null;
        }
      }

      if (position == null) {
        debugPrint("❌ Posisi tidak ditemukan (null)");
        return;
      }

      // Validasi lokasi dummy (0,0)
      if (position.latitude.abs() < 0.01 && position.longitude.abs() < 0.01) {
        debugPrint("❌ Lokasi tidak wajar (0,0)");
        return;
      }
      // Kalau akurasi jelek (>200m), skip
      if (position.accuracy > 200) {
        debugPrint("❌ Akurasi lokasi buruk: ${position.accuracy} meter");
        return;
      }

      debugPrint(
        "📍 Akan update posisi ke Firestore: lat=${position.latitude}, lng=${position.longitude}, accuracy=${position.accuracy}, fromCache=$fromCache",
      );

      final user = currentUser;
      if (user == null) return;

      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        'username': user.username ?? '',
        'role': user.role ?? 'karyawan',
        'location': {
          'latitude': position.latitude,
          'longitude': position.longitude,
          'timestamp': DateTime.now().toIso8601String(),
        },
        'isOnline': true,
        'lastOnline': DateTime.now().toIso8601String(),
      }, SetOptions(merge: true));

      debugPrint("✅ Lokasi ${user.username} diupdate ke Firestore");
    } catch (e) {
      debugPrint("❌ Gagal update lokasi: $e");
    }
  }

  // Set status user jadi offline kalau keluar app
  Future<void> _setOfflineStatus() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
          'isOnline': false,
          'lastOnline': DateTime.now().toIso8601String(),
        }, SetOptions(merge: true));
        debugPrint("🚪 ${user.uid} -> Offline");
      }
    } catch (e) {
      debugPrint("❌ Gagal set offline: $e");
    }
  }

  // Dengerin lokasi semua user, update marker di peta
  void _listenToUsers() {
    debugPrint('[DEBUG] _listenToUsers dipanggil untuk user: ${currentUser?.username}, role: ${currentUser?.role}');
    FirebaseFirestore.instance
        .collection('users')
        .snapshots()
        .listen(
      (snapshot) {
        if (!mounted) return;
        Set<Marker> tempMarkers = {};
        final now = DateTime.now();
        for (var doc in snapshot.docs) {
          final data = doc.data();
          try {
            final location = data['location'];
            final lastOnlineStr = data['lastOnline'] ?? null;
            final isOnline = data['isOnline'] ?? false;
            final username = data['username'] ?? 'Unknown';
            final isCurrentUser = doc.id == currentUser?.uid;
            DateTime? lastOnline;
            if (lastOnlineStr != null) {
              try {
                lastOnline = DateTime.tryParse(lastOnlineStr);
              } catch (_) {
                lastOnline = null;
              }
            }
            debugPrint('[PRESENCE] $username | isOnline: $isOnline | lastOnline: $lastOnline');
            if (location != null &&
                location['latitude'] != null &&
                location['longitude'] != null) {
              final LatLng position = LatLng(
                (location['latitude'] as num).toDouble(),
                (location['longitude'] as num).toDouble(),
              );
              DateTime? locTime;
              if (location['timestamp'] != null) {
                locTime = DateTime.tryParse(location['timestamp']);
              }
              // Kalau lokasi user udah lama (>10 menit), skip
              if (locTime != null &&
                  now.difference(locTime).inMinutes > 10) {
                continue;
              }
              // Warna marker sesuai status
              BitmapDescriptor color;
              if (isCurrentUser) {
                color = BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueCyan); // biru muda untuk "Saya"
              } else if (isOnline == true && lastOnline != null && now.difference(lastOnline).inMinutes <= 2) {
                color = BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen); // hijau untuk online
              } else {
                color = BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed); // merah untuk offline
              }
              tempMarkers.add(
                Marker(
                  markerId: MarkerId(username + position.toString()),
                  position: position,
                  infoWindow: InfoWindow(
                    title: isCurrentUser ? "$username (Saya)" : username,
                    snippet: isCurrentUser ? "Lokasi Anda" : (isOnline == true && lastOnline != null && now.difference(lastOnline).inMinutes <= 2 ? "Online" : "Offline"),
                  ),
                  icon: color,
                ),
              );
            }
          } catch (e) {
            debugPrint('❌ Error baca user data: $e');
          }
        }
        setState(() {
          _googleMarkers = tempMarkers;
        });
        
        // Tampilkan info window untuk semua marker secara otomatis
        if (_mapController != null && tempMarkers.isNotEmpty) {
          // Delay sedikit agar marker sudah ter-render
          Future.delayed(const Duration(milliseconds: 500), () {
            for (var marker in tempMarkers) {
              _mapController!.showMarkerInfoWindow(marker.markerId);
            }
          });
        }
      },
      onError: (error) {
        debugPrint('❌ Stream Firestore error: $error');
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    try {
      // Kalau masih loading, tampilkan loading
      if (isLoading) {
        return Scaffold(
          appBar: AppBar(title: const Text('Lokasi Karyawan')),
          body: const Center(child: CircularProgressIndicator()),
        );
      }

      // Tampilkan peta dan legend warna
      return Scaffold(
        appBar: AppBar(title: const Text('Lokasi Karyawan')),
        endDrawer: const AppDrawer(),
        body: Column(
          children: [
            Expanded(
              child: GoogleMap(
                initialCameraPosition: CameraPosition(
                  target: _initialCenter,
                  zoom: 14,
                ),
                mapType: MapType.satellite,
                markers: _googleMarkers,
                onMapCreated: (controller) {
                  _mapController = controller;
                  // Tampilkan info window untuk semua marker yang sudah ada
                  if (_googleMarkers.isNotEmpty) {
                    Future.delayed(const Duration(milliseconds: 1000), () {
                      for (var marker in _googleMarkers) {
                        controller.showMarkerInfoWindow(marker.markerId);
                      }
                    });
                  }
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 16.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _LegendDot(color: Colors.cyan, label: 'Saya'),
                  const SizedBox(width: 16),
                  _LegendDot(color: Colors.green, label: 'Online'),
                  const SizedBox(width: 16),
                  _LegendDot(color: Colors.red, label: 'Offline'),
                ],
              ),
            ),
          ],
        ),
      );
    } catch (e) {
      debugPrint('❌ Error in build method: $e');
      return Scaffold(
        appBar: AppBar(title: const Text('Error')),
        body: const Center(
          child: Text(
            'Terjadi kesalahan saat memuat peta. Silakan coba lagi.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
  }
}

// Widget legend warna di bawah peta
class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;
  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.black12),
          ),
        ),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 13)),
      ],
    );
  }
}
// Selesai, tinggal dipakai di menu drawer buat semua role
