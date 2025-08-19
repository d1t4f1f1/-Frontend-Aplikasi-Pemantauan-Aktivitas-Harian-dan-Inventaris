// Halaman Tactical WO (Work Order) - Buat ngatur, lihat, dan update task harian
import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart'; // Buat chart status
import 'package:file_picker/file_picker.dart'; // (Dulu buat upload Excel)
import 'package:excel/excel.dart' as ex;
import 'package:shared_preferences/shared_preferences.dart'; // Buat simpan data lokal
import 'package:image_picker/image_picker.dart'; // Buat ambil foto
import 'dart:convert';
import 'dart:typed_data';
import 'dart:io' if (dart.library.html) 'dart:html' as html;
import 'drawer.dart'; // Drawer navigasi
import '../widgets/modern_card.dart';
import '../widgets/modern_chart_card.dart';
import 'package:cloud_firestore/cloud_firestore.dart'; // Firebase
import 'package:firebase_auth/firebase_auth.dart';
import '../services/auth_service.dart';
import '../services/status_utils.dart';
import '../models/user_model.dart';

// Widget utama halaman Tactical WO
class TacticalWOPage extends StatefulWidget {
  const TacticalWOPage({super.key});

  @override
  _TacticalWOPageState createState() => _TacticalWOPageState();
}

class _TacticalWOPageState extends State<TacticalWOPage> {
  // Data work order dikelompokkan per kategori
  Map<String, List<Map<String, dynamic>>> categorizedWorkOrders = {
    'Common': [],
    'Boiler': [],
    'Turbin': [],
  };

  // Buat ngitung status task (buat chart)
  Map<String, int> statusCount = {
    'Close': 0,
    'WShutt': 0,
    'WMatt': 0,
    'Inprogress': 0,
    'Reschedule': 0,
    'Pilih Status': 0, // Buat yang belum dipilih statusnya
  };

  String selectedFileName = 'Tidak ada file yang dipilih'; // Nama file Excel (kalau upload)
  bool isLoadingFile = false; // Loading file Excel
  bool isSyncingFirebase = false; // Loading sinkronisasi Firebase
  final ImagePicker _picker = ImagePicker(); // Buat ambil foto
  
  // Instance Firebase
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  String? _currentUserId;

  // Data user yang lagi login
  UserModel? currentUser;

  // List username anggota (buat dropdown PIC)
  List<String> anggotaUsernames = [];

  @override
  void initState() {
    super.initState();
    _getCurrentUser(); // Ambil user login
    _loadAnggotaUsernames(); // Ambil semua username anggota
    _loadSavedData(); // Cek data lokal
    _initializeEmptyRows(); // Siapkan baris kosong
    _loadFromFirebase(); // Ambil data dari Firebase
  }

  // Ambil user yang lagi login
  void _getCurrentUser() async {
    final user = _auth.currentUser;
    if (user != null) {
      _currentUserId = user.uid;
      // Ambil data user dari Firestore
      currentUser = await AuthService().getCurrentUserData();
    } else {
      // Kalau user anonymous
      _currentUserId = 'anonymous_user';
    }
    setState(() {});
  }

  // Ambil semua username anggota (kecuali admin)
  Future<void> _loadAnggotaUsernames() async {
    final users = await AuthService().getAllUsers();
    setState(() {
      anggotaUsernames = users
        .where((u) => u.role.toLowerCase() != 'admin')
        .map((u) => u.username)
        .toList();
    });
  }

  // Siapkan baris kosong di setiap kategori
  void _initializeEmptyRows() {
    categorizedWorkOrders.forEach((key, value) {
      if (value.isEmpty) {
        value.add({
          'no': 1,
          'wo': '',
          'desc': '',
          'typeWO': '',
          'pic': '',
          'status': null,
          'photo': false,
          'photoPath': null,
          'photoData': null,
          'timestamp': DateTime.now().toIso8601String(),
          'userId': _currentUserId ?? '',
          'jenis_wo': 'Tactical',
        });
      } else {
        // Perbaiki penomoran kalau ada duplikat
        for (int i = 0; i < value.length; i++) {
          value[i]['no'] = i + 1;
        }
      }
    });
  }

  // Ambil data dari Firebase
  Future<void> _loadFromFirebase() async {
    if (_currentUserId == null) return;

    setState(() {
      isSyncingFirebase = true;
    });

    try {
      // Ambil data tactical work order dari Firestore
      final tacticalSnapshot = await _firestore
          .collection('tactical_work_order')
          .get();

      // Kelompokkan data per kategori
      Map<String, List<Map<String, dynamic>>> firebaseData = {
        'Common': [],
        'Boiler': [],
        'Turbin': [],
      };

      // Proses tiap dokumen dari Firebase
      for (var doc in tacticalSnapshot.docs) {
        final data = doc.data();
        if (data['category'] != null) {
          final category = data['category'] as String;
          if (firebaseData.containsKey(category)) {
            firebaseData[category]!.add(Map<String, dynamic>.from(data));
          }
        }
      }

      // Urutkan berdasarkan nomor
      firebaseData.forEach((category, workOrders) {
        workOrders.sort((a, b) => (a['no'] ?? 0).compareTo(b['no'] ?? 0));
      });

      setState(() {
        categorizedWorkOrders = firebaseData;
      });

      _initializeEmptyRows();
      _recalculateStatusCount();
      // Update status count di Firestore biar konsisten
      await _firestore
          .collection('status_counts')
          .doc('stat_tactical')
          .set({
        'close': statusCount['Close'],
        'wshutt': statusCount['WShutt'],
        'wmatt': statusCount['WMatt'],
        'inprogress': statusCount['Inprogress'],
        'reschedule': statusCount['Reschedule'],
        'lastupdated': FieldValue.serverTimestamp(),
      });

      // Ambil status count
      final statusSnapshot = await _firestore
          .collection('status_counts')
          .doc('stat_tactical')
          .get();

      if (statusSnapshot.exists) {
        final data = statusSnapshot.data() as Map<String, dynamic>;
        setState(() {
          statusCount = {
            'Close': data['close'] ?? 0,
            'WShutt': data['wshutt'] ?? 0,
            'WMatt': data['wmatt'] ?? 0,
            'Inprogress': data['inprogress'] ?? 0,
            'Reschedule': data['reschedule'] ?? 0,
            'Pilih Status': data['pilih_status'] ?? 0, // Status belum dipilih
          };
        });
        print('_loadFromFirebase: statusCount dari Firestore: $statusCount');
      } else {
        // Kalau belum ada, hitung dari data lokal
        _recalculateStatusCount();
      }
      
      // Selalu recalculate status count dari data lokal biar akurat
      _recalculateStatusCount();
    } catch (e) {
      print('Error loading from Firebase: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error loading from Firebase: $e'),
          backgroundColor: Colors.orange,
        ),
      );
      // Fallback: hitung ulang status count kalau gagal load
      _recalculateStatusCount();
    } finally {
      setState(() {
        isSyncingFirebase = false;
      });
    }
  }

  // Save to Firebase and update status counts
  // This function ensures that the pie chart data is always synchronized with the table data
  Future<void> _saveToFirebase() async {
    if (_currentUserId == null) return;

    setState(() {
      isSyncingFirebase = true;
    });

    try {
      // Recalculate status count from current data to ensure accuracy
      _recalculateStatusCount();
      
      // Save tactical work orders ke koleksi tactical_work_order (flat structure)
      final batch = _firestore.batch();
      
      categorizedWorkOrders.forEach((category, workOrders) {
        for (var wo in workOrders) {
          if (wo['wo'].toString().trim().isNotEmpty) {
            // Buat document ID unik berdasarkan WO dan timestamp
            final docId = '${wo['wo']}_${wo['timestamp']?.toString().replaceAll(RegExp(r'[^a-zA-Z0-9]'), '') ?? DateTime.now().millisecondsSinceEpoch}';
            
            final docRef = _firestore.collection('tactical_work_order').doc(docId);
            
            batch.set(docRef, {
              'category': category,
              'no': wo['no'],
              'wo': wo['wo'],
              'desc': wo['desc'],
              'typeWO': wo['typeWO'],
              'pic': wo['pic'],
              'status': wo['status'],
              'photo': wo['photo'],
              'photoPath': wo['photoPath'],
              'photoData': wo['photoData'],
              'timestamp': wo['timestamp'],
              'userId': _currentUserId,
              'jenis_wo': 'Tactical',
              'createdAt': FieldValue.serverTimestamp(),
              'updatedAt': FieldValue.serverTimestamp(),
            });
          }
        }
      });

      await batch.commit();

      // Save status counts with recalculated data
      await _firestore
          .collection('status_counts')
          .doc('stat_tactical')
          .set({
        'close': statusCount['Close'],
        'wshutt': statusCount['WShutt'],
        'wmatt': statusCount['WMatt'],
        'inprogress': statusCount['Inprogress'],
        'reschedule': statusCount['Reschedule'],
        'pilih_status': statusCount['Pilih Status'], // Tambahkan status yang belum dipilih
        'lastupdated': FieldValue.serverTimestamp(),
      });

      // Save completed work orders to history
      await _saveCompletedToHistory();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Data berhasil disinkronisasi ke Firebase'),
          backgroundColor: Colors.green,
        ),
      );

    } catch (e) {
      print('Error saving to Firebase: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error saving to Firebase: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      setState(() {
        isSyncingFirebase = false;
      });
    }
  }

  // Save completed work orders to history
  Future<void> _saveCompletedToHistory() async {
    if (_currentUserId == null) return;

    try {
      final batch = _firestore.batch();

      categorizedWorkOrders.forEach((category, workOrders) {
        for (var wo in workOrders) {
          if (wo['status'] == 'Close' && wo['wo'].toString().isNotEmpty) {
            final historyRef = _firestore
                .collection('work_order_history')
                .doc('wo_${wo['wo']}_${wo['timestamp']}');

            batch.set(historyRef, {
              'tanggal': wo['timestamp'],
              'wo': wo['wo'],
              'desc': wo['desc'],
              'typeWO': wo['typeWO'],
              'status': wo['status'],
              'jenis_wo': 'Tactical',
              'pic': wo['pic'],
              'category': category,
              'userId': _currentUserId,
              'photoData': wo['photoData'],
              'createdAt': FieldValue.serverTimestamp(),
            });
          }
        }
      });

      await batch.commit();
    } catch (e) {
      print('Error saving to history: $e');
    }
  }

  // Load data yang tersimpan dari SharedPreferences
  Future<void> _loadSavedData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedData = prefs.getString('tactical_work_orders');
      final savedStatusCount = prefs.getString('tactical_status_count');

      if (savedData != null) {
        final decodedData = json.decode(savedData);
        if (decodedData is Map<String, dynamic> || decodedData is Map) {
          setState(() {
            categorizedWorkOrders = decodedData.map(
              (key, value) => MapEntry(
                key,
                (value as List)
                    .where((item) => item is Map)
                    .map((item) => Map<String, dynamic>.from(item as Map))
                    .toList(),
              ),
            );
          });
          _recalculateStatusCount();
        } else {
          // Jika data tidak valid, inisialisasi kosong
          setState(() {
            categorizedWorkOrders = {
              'Common': [],
              'Boiler': [],
              'Turbin': [],
            };
          });
          _initializeEmptyRows();
        }
      }

      if (savedStatusCount != null) {
        final decodedStatusCount = json.decode(savedStatusCount);
        if (decodedStatusCount is Map<String, dynamic> || decodedStatusCount is Map) {
          setState(() {
            statusCount = decodedStatusCount.map(
              (key, value) => MapEntry(key, value as int),
            );
          });
        } else {
          _recalculateStatusCount();
        }
      } else {
        // Jika tidak ada saved status count, recalculate dari data
        _recalculateStatusCount();
      }
    } catch (e) {
      print('Error loading saved data: $e');
      _initializeEmptyRows();
    }
  }

  // Recalculate status count from existing data
  void _recalculateStatusCount() {
    Map<String, int> newStatusCount = {
      'Close': 0,
      'WShutt': 0,
      'WMatt': 0,
      'Inprogress': 0,
      'Reschedule': 0,
      'Pilih Status': 0, // Tambahkan status yang belum dipilih
    };

    int totalWorkOrders = 0;

    categorizedWorkOrders.forEach((category, workOrders) {
      for (var wo in workOrders) {
        // Filter berdasarkan role untuk karyawan
        bool shouldCount = true;
        if (currentUser?.role.toLowerCase() == 'karyawan') {
          final pic = wo['pic']?.toString().toLowerCase() ?? '';
          final username = currentUser?.username.toLowerCase() ?? '';
          shouldCount = pic == username;
        }
        
        // Hitung hanya WO yang memiliki WO number (tidak kosong) dan sesuai filter
        if (wo['wo'].toString().trim().isNotEmpty && shouldCount) {
          totalWorkOrders++;
          
          // Normalisasi status
          String status = wo['status']?.toString() ?? '';
          String? normalizedStatus = normalizeStatus(status);
          
          // Jika status null, empty, atau tidak valid, masukkan ke "Pilih Status"
          if (normalizedStatus == null || normalizedStatus.isEmpty || normalizedStatus == 'null') {
            newStatusCount['Pilih Status'] = newStatusCount['Pilih Status']! + 1;
          } else if (newStatusCount.containsKey(normalizedStatus)) {
            newStatusCount[normalizedStatus] = newStatusCount[normalizedStatus]! + 1;
          } else {
            // Jika status tidak dikenal, masukkan ke "Pilih Status"
            newStatusCount['Pilih Status'] = newStatusCount['Pilih Status']! + 1;
          }
        }
      }
    });

    print('Total work orders: $totalWorkOrders');
    print('Status count: $newStatusCount');
    
    // Debug: print detail per kategori
    categorizedWorkOrders.forEach((category, workOrders) {
      int categoryCount = 0;
      if (currentUser?.role.toLowerCase() == 'karyawan') {
        categoryCount = workOrders.where((wo) {
          final pic = wo['pic']?.toString().toLowerCase() ?? '';
          final username = currentUser?.username.toLowerCase() ?? '';
          return wo['wo'].toString().trim().isNotEmpty && pic == username;
        }).length;
      } else {
        categoryCount = workOrders.where((wo) => wo['wo'].toString().trim().isNotEmpty).length;
      }
      print('$category: $categoryCount work orders');
    });

    setState(() {
      statusCount = newStatusCount;
    });
    
    print('_recalculateStatusCount: statusCount setelah setState: $statusCount');
  }


  Future<void> _saveData() async {
    try {
      // Save to local storage
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'tactical_work_orders',
        json.encode(categorizedWorkOrders),
      );
      await prefs.setString(
        'tactical_status_count',
        json.encode(statusCount),
      );

      // Save to history
      await _saveToHistory();

      // Save to Firebase
      await _saveToFirebase();

    } catch (e) {
      print('Error saving data: $e');
    }
  }

  // Simpan ke history untuk sinkronisasi
  Future<void> _saveToHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      List<String> historyList =
          prefs.getStringList('work_order_history') ?? [];

      categorizedWorkOrders.forEach((category, workOrders) {
        for (var wo in workOrders) {
          if (wo['status'] == 'Close' && wo['wo'].toString().isNotEmpty) {
            final historyItem = {
              'category': category,
              'workOrder': wo['wo'],
              'description': wo['desc'],
              'pic': wo['pic'],
              'typeWO': wo['typeWO'],
              'status': wo['status'],
              'hasPhoto': wo['photo'],
              'photoData': wo['photoData'],
              'timestamp': wo['timestamp'] ?? DateTime.now().toIso8601String(),
              'type': 'Tactical',
              'date': DateTime.parse(
                wo['timestamp'] ?? DateTime.now().toIso8601String(),
              ).toString().substring(0, 10),
            };

            bool exists = false;
            for (int i = 0; i < historyList.length; i++) {
              try {
                final decoded = json.decode(historyList[i]);
                if (decoded['workOrder'] == wo['wo'] &&
                    decoded['type'] == 'Tactical') {
                  historyList[i] = json.encode(historyItem);
                  exists = true;
                  break;
                }
              } catch (e) {
                print('Error decoding history item: $e');
              }
            }

            if (!exists) {
              historyList.add(json.encode(historyItem));
            }
          }
        }
      });

      await prefs.setStringList('work_order_history', historyList);
      print('Saved ${historyList.length} items to history');
    } catch (e) {
      print('Error saving to history: $e');
    }
  }

  Widget _buildPieChart() {
    final colors = {
      'Close': Colors.green,
      'WShutt': Colors.orange,
      'WMatt': Colors.yellow.shade700,
      'Inprogress': Colors.blue,
      'Reschedule': Colors.red,
      'Pilih Status': Colors.grey, // Tambahkan warna untuk status yang belum dipilih
    };

    print('_buildPieChart: statusCount yang dikirim: $statusCount');
    print('_buildPieChart: Pilih Status value: ${statusCount['Pilih Status']}');

    return ModernPieChart(
      data: statusCount,
      colors: colors,
    );
  }

  // Update status and recalculate status count to keep pie chart synchronized
  void _updateStatus(String kategori, int index, String? newStatus) {
    setState(() {
      categorizedWorkOrders[kategori]![index]['status'] = newStatus;
      // Update timestamp saat status berubah
      categorizedWorkOrders[kategori]![index]['timestamp'] = DateTime.now().toIso8601String();
    });
    // Recalculate status count setelah update status
    _recalculateStatusCount();
    // Save data setelah update status
    _saveData();
  }

  void _uploadPhoto(String kategori, int index) async {
    final row = categorizedWorkOrders[kategori]![index];
    final isMyTask = row['pic']?.toString().toLowerCase() == (currentUser?.username.toLowerCase() ?? '');
    final isAdmin = currentUser?.isAdmin == true;
    final isEmptyRow = row['wo'].toString().trim().isEmpty;

    // Validasi izin
    if (!isEmptyRow && !isMyTask && !isAdmin) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Anda hanya dapat mengupload foto untuk task yang ditugaskan kepada Anda'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    try {
      final ImageSource? source = await showDialog<ImageSource>(
        context: context,
        builder: (BuildContext context) {
          return AlertDialog(
            title: Text('Pilih Sumber Foto'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: Icon(Icons.camera_alt),
                  title: Text('Kamera'),
                  onTap: () => Navigator.pop(context, ImageSource.camera),
                ),
                ListTile(
                  leading: Icon(Icons.photo_library),
                  title: Text('Galeri'),
                  onTap: () => Navigator.pop(context, ImageSource.gallery),
                ),
              ],
            ),
          );
        },
      );

      if (source == null) return;

      final XFile? image = await _picker.pickImage(
        source: source,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
      );

      if (image != null) {
        final Uint8List imageBytes = await image.readAsBytes();
        final String base64Image = base64Encode(imageBytes);

        setState(() {
          categorizedWorkOrders[kategori]![index]['photo'] = true;
          categorizedWorkOrders[kategori]![index]['photoPath'] = image.path;
          categorizedWorkOrders[kategori]![index]['photoData'] = base64Image;
          categorizedWorkOrders[kategori]![index]['timestamp'] =
              DateTime.now().toIso8601String();
        });

        await _saveData();

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Foto berhasil diupload!'),
            backgroundColor: Colors.green,
            action: SnackBarAction(
              label: 'Lihat',
              onPressed: () => _showPhotoPreview(kategori, index),
            ),
          ),
        );
      }
    } catch (e) {
      print('Error uploading photo: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal upload foto: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _deletePhoto(String kategori, int index) async {
    final row = categorizedWorkOrders[kategori]![index];
    final isMyTask = row['pic']?.toString().toLowerCase() == (currentUser?.username.toLowerCase() ?? '');
    final isAdmin = currentUser?.isAdmin == true;

    if (!isMyTask && !isAdmin) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Anda tidak memiliki izin untuk menghapus foto ini'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    // Konfirmasi penghapusan
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text('Konfirmasi'),
          content: Text('Apakah Anda yakin ingin menghapus foto untuk WO: ${row['wo']}?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              child: Text('Hapus'),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      setState(() {
        categorizedWorkOrders[kategori]![index]['photo'] = false;
        categorizedWorkOrders[kategori]![index]['photoPath'] = null;
        categorizedWorkOrders[kategori]![index]['photoData'] = null;
        categorizedWorkOrders[kategori]![index]['timestamp'] = DateTime.now().toIso8601String();
      });

      await _saveData();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Foto berhasil dihapus'),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  void _showPhotoPreview(String kategori, int index) {
    final row = categorizedWorkOrders[kategori]![index];
    final String? photoData = row['photoData'];
    final isMyTask = row['pic']?.toString().toLowerCase() == (currentUser?.username.toLowerCase() ?? '');
    final isAdmin = currentUser?.isAdmin == true;

    if (photoData == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Tidak ada foto untuk ditampilkan')),
      );
      return;
    }

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return Dialog(
          child: Container(
            padding: EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Foto Work Order: ${row['wo']}',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                SizedBox(height: 8),
                Text(
                  'PIC: ${row['pic']}',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
                SizedBox(height: 16),
                Container(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(context).size.height * 0.6,
                    maxWidth: MediaQuery.of(context).size.width * 0.8,
                  ),
                  child: Image.memory(
                    base64Decode(photoData),
                    fit: BoxFit.contain,
                  ),
                ),
                SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text('Tutup'),
                    ),
                    // Hanya tampilkan tombol ganti/hapus jika user adalah PIC atau admin
                    if (isMyTask || isAdmin) ...[
                      ElevatedButton(
                        onPressed: () {
                          Navigator.pop(context);
                          _uploadPhoto(kategori, index);
                        },
                        child: Text('Ganti Foto'),
                      ),
                      ElevatedButton(
                        onPressed: () {
                          Navigator.pop(context);
                          _deletePhoto(kategori, index);
                        },
                        style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
                        child: Text('Hapus Foto'),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _checkAndAddNewRow(String kategori) async {
    // Fungsi ini tidak menambahkan baris kosong otomatis lagi
    // User harus menggunakan tombol "Tambah Baris" untuk menambah baris baru
  }

  void _updateRowData(
    String kategori,
    int index,
    String field,
    String value,
  ) async {
    setState(() {
      categorizedWorkOrders[kategori]![index][field] = value;
      categorizedWorkOrders[kategori]![index]['timestamp'] =
          DateTime.now().toIso8601String();
    });

    _checkAndAddNewRow(kategori);
    _recalculateStatusCount(); // Recalculate status count setelah update data
    await _saveData();
  }

  // Manual sync button
  Future<void> _manualSync() async {
    await _saveToFirebase();
  }

  Widget _buildTable(String kategori) {
    final list = categorizedWorkOrders[kategori]!;
    
    // Filter data berdasarkan role dan PIC untuk karyawan
    List<Map<String, dynamic>> filteredList = [];
    if (currentUser?.role.toLowerCase() == 'karyawan') {
      // Karyawan hanya lihat tugas yang PIC nya sesuai dengan username mereka
      filteredList = list.where((item) {
        final pic = item['pic']?.toString().toLowerCase() ?? '';
        final username = currentUser?.username.toLowerCase() ?? '';
        return pic == username; // Hanya lihat tugas yang sesuai PIC, tidak ada baris kosong
      }).toList();
    } else {
      // Admin, supervisor, gudang bisa lihat semua
      filteredList = List.from(list);
    }
    
    // Hapus loading check di sini, langsung render tabel
    // Setelah data tampil, user bisa edit status, upload foto, dan tambah baris baru
    // Baris kosong tidak ditambahkan otomatis lagi

    // Urutkan: PM di atas, lalu CM, tanpa baris kosong
    final sortedList = [
      ...filteredList.where((item) => (item['typeWO']?.toString().toUpperCase() ?? '') == 'PM'),
      ...filteredList.where((item) => (item['typeWO']?.toString().toUpperCase() ?? '') == 'CM'),
      ...filteredList.where((item) => (item['typeWO']?.toString().toUpperCase() != 'PM' && item['typeWO']?.toString().toUpperCase() != 'CM' && (item['typeWO']?.toString().isNotEmpty ?? false))),
    ];

    return ModernCard(
      margin: EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.green.shade100,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(Icons.work, color: Colors.green.shade700, size: 20),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      kategori,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: Colors.grey.shade800,
                      ),
                    ),
                    Text(
                      '${filteredList.where((item) => item['wo'].toString().trim().isNotEmpty).length} work orders',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 16),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingRowColor: WidgetStateProperty.all(Colors.green.shade50),
              headingTextStyle: TextStyle(
                color: Colors.green.shade800,
                fontWeight: FontWeight.bold,
                fontSize: 12,
              ),
              dataRowHeight: 60,
              columnSpacing: 16,
              columns: const [
                DataColumn(label: Text('No')),
                DataColumn(label: Text('Work Order')),
                DataColumn(label: Text('Deskripsi')),
                DataColumn(label: Text('Type WO')),
                DataColumn(label: Text('PIC')),
                DataColumn(label: Text('Status')),
                DataColumn(label: Text('Foto')),
              ],
              rows: List.generate(sortedList.length, (index) {
                final row = sortedList[index];
                final isEmptyRow = row['wo'].toString().trim().isEmpty;
                final isMyTask = row['pic']?.toString().toLowerCase() == (currentUser?.username.toLowerCase() ?? '');
                final isAdmin = currentUser?.isAdmin == true;
                return DataRow(
                  color: WidgetStateProperty.resolveWith<Color?>((Set<WidgetState> states) {
                    if (isEmptyRow) return Colors.grey.shade50;
                    return null;
                  }),
                  cells: [
                    DataCell(Text('${index + 1}')),
                    DataCell(
                      SizedBox(
                        width: 120,
                        child: TextFormField(
                          initialValue: row['wo'].toString(),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            hintText: 'WO-001',
                            hintStyle: TextStyle(color: Colors.grey.shade400),
                          ),
                          onChanged: (val) => _updateRowData(kategori, index, 'wo', val),
                          enabled: isEmptyRow || isMyTask || isAdmin,
                        ),
                      ),
                    ),
                    DataCell(
                      SizedBox(
                        width: 400,
                        child: TextFormField(
                          initialValue: row['desc'].toString(),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            hintText: 'Deskripsi pekerjaan...',
                            hintStyle: TextStyle(color: Colors.grey.shade400),
                          ),
                          maxLines: 2,
                          onChanged: (val) => _updateRowData(kategori, index, 'desc', val),
                          enabled: isEmptyRow || isMyTask || isAdmin,
                        ),
                      ),
                    ),
                    DataCell(
                      SizedBox(
                        width: 100,
                        child: TextFormField(
                          initialValue: row['typeWO'].toString(),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            hintText: 'Type WO',
                            hintStyle: TextStyle(color: Colors.grey.shade400),
                          ),
                          onChanged: (val) => _updateRowData(kategori, index, 'typeWO', val),
                          enabled: isEmptyRow || isMyTask || isAdmin,
                        ),
                      ),
                    ),
                    DataCell(
                      SizedBox(
                        width: 150,
                        child: DropdownButtonFormField<String>(
                          value: anggotaUsernames.contains(row['pic']) ? row['pic'] : null,
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            hintText: 'Pilih PIC',
                            hintStyle: TextStyle(color: Colors.grey.shade400),
                          ),
                          items: anggotaUsernames
                              .map((username) => DropdownMenuItem(
                                    value: username,
                                    child: Text(username),
                                  ))
                              .toList(),
                          onChanged: (isEmptyRow || isMyTask || isAdmin)
                              ? (val) => _updateRowData(kategori, index, 'pic', val ?? '')
                              : null,
                          isExpanded: true,
                        ),
                      ),
                    ),
                    DataCell(
                      SizedBox(
                        width: 120,
                        child: DropdownButton<String?>(
                          value: StatusUtils.getValidStatuses().contains(normalizeStatus(row['status'])) ? normalizeStatus(row['status']) : 'Pilih Status',
                          hint: Text('Pilih Status', style: TextStyle(fontSize: 12)),
                          isExpanded: true,
                          items: StatusUtils.getValidStatuses().map((status) => DropdownMenuItem(value: status, child: Text(status))).toList(),
                          onChanged: (isEmptyRow || isMyTask || isAdmin) ? (val) => _updateStatus(kategori, index, val) : null,
                        ),
                      ),
                    ),
                    DataCell(
                      SizedBox(
                        width: 120,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Icon status foto (hanya indikator, tidak bisa diklik)
                            Icon(
                              row['photo'] ? Icons.check_circle : Icons.cancel,
                              color: row['photo'] ? Colors.green : Colors.red,
                              size: 20,
                            ),
                            SizedBox(width: 4),
                            // Tombol utama untuk foto (upload/lihat/ganti)
                            IconButton(
                              icon: Icon(
                                row['photo'] ? Icons.photo : Icons.camera_alt,
                                size: 20,
                                color: row['photo'] ? Colors.green : Colors.grey,
                              ),
                              onPressed: (isEmptyRow || isMyTask || isAdmin) 
                                ? (row['photo'] 
                                    ? () => _showPhotoPreview(kategori, index)  // Jika ada foto, tampilkan preview
                                    : () => _uploadPhoto(kategori, index))      // Jika tidak ada foto, upload
                                : null,
                              tooltip: row['photo'] ? 'Lihat/Ganti Foto' : 'Upload Foto',
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              }),
            ),
          ),
          SizedBox(height: 20),
        ],
      ),
    );
  }

  String? normalizeStatus(String? status) {
    return StatusUtils.normalizeStatus(status);
  }

  @override
  Widget build(BuildContext context) {
    if (isSyncingFirebase) {
      return Scaffold(
        backgroundColor: Colors.grey.shade50,
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0,
          title: Text(
            'Tactical WO',
            style: TextStyle(
              color: Colors.grey.shade800,
              fontWeight: FontWeight.bold,
            ),
          ),
          iconTheme: IconThemeData(color: Colors.grey.shade800),
          actions: [
            Builder(
              builder: (context) => IconButton(
                icon: Icon(Icons.menu, color: Colors.grey.shade800),
                onPressed: () => Scaffold.of(context).openEndDrawer(),
              ),
            ),
          ],
        ),
        endDrawer: AppDrawer(),
        body: Center(child: CircularProgressIndicator()),
      );
    }
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: Text(
          'Tactical WO',
          style: TextStyle(
            color: Colors.grey.shade800,
            fontWeight: FontWeight.bold,
          ),
        ),
        iconTheme: IconThemeData(color: Colors.grey.shade800),
        actions: [
          IconButton(
            icon: Icon(Icons.save, color: Colors.green.shade700),
            tooltip: 'Save',
            onPressed: () async {
              try {
                await _saveToFirebase();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Data berhasil disimpan ke Firebase'), backgroundColor: Colors.green),
                );
              } catch (e) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Gagal menyimpan data: $e'), backgroundColor: Colors.red),
                );
              }
            },
          ),
          Builder(
            builder: (context) => IconButton(
              icon: Icon(Icons.menu, color: Colors.grey.shade800),
              onPressed: () => Scaffold.of(context).openEndDrawer(),
            ),
          ),
        ],
      ),
      endDrawer: AppDrawer(),
      body: ListView(
        padding: EdgeInsets.all(16),
        children: [
          // Bagian upload file Excel dihapus sesuai permintaan
          // SizedBox(height: 24),

          // Info for Members
          if (currentUser != null && !currentUser!.isAdmin) ...[
            Container(
              padding: EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.blue.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.blue.shade200),
              ),
              child: Row(
                children: [
                  Icon(Icons.info, color: Colors.blue.shade600, size: 24),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Halo ${currentUser!.username}!',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Colors.blue.shade700,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Anda hanya dapat melihat dan mengelola task PM dan CM yang ditugaskan kepada Anda',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.blue.shade600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: 24),
          ],

          // Tables
          _buildTable('Common'),
          _buildTable('Boiler'),
          _buildTable('Turbin'),

          // Chart Section
          ModernChartCard(
            title: 'Status Work Orders',
            subtitle: 'Distribusi status pekerjaan tactical',
            height: 400,
            chart: _buildPieChart(),
            actions: [
              IconButton(
                icon: Icon(Icons.refresh, color: Colors.blue),
                onPressed: () async {
                  setState(() {
                    isSyncingFirebase = true;
                  });
                  await _loadFromFirebase();
                  setState(() {
                    isSyncingFirebase = false;
                  });
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Diagram berhasil diperbarui'),
                      backgroundColor: Colors.green,
                    ),
                  );
                },
                tooltip: 'Refresh diagram',
              ),
            ],
          ),
        ],
      ),
    );
  }
}