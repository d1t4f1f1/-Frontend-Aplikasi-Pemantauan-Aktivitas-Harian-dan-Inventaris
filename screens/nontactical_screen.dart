import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:file_picker/file_picker.dart';
import 'package:excel/excel.dart' as ex;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:image_picker/image_picker.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'drawer.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../services/auth_service.dart';
import '../services/status_utils.dart';
import '../models/user_model.dart';

class NonTacticalWOPage extends StatefulWidget {
  const NonTacticalWOPage({super.key});

  @override
  _NonTacticalWOPageState createState() => _NonTacticalWOPageState();
}

class _NonTacticalWOPageState extends State<NonTacticalWOPage> {
  Map<String, List<Map<String, dynamic>>> categorizedWorkOrders = {
    'Common': [],
    'Boiler': [],
    'Turbin': [],
  };

  Map<String, int> statusCount = {
    'Close': 0,
    'WShutt': 0,
    'WMatt': 0,
    'Inprogress': 0,
    'Reschedule': 0,
  };

  String selectedFileName = 'Tidak ada file yang dipilih';
  bool isLoadingFile = false;
  bool isSyncingFirebase = false;
  final ImagePicker _picker = ImagePicker();

  // Firebase instances
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final AuthService _authService = AuthService();
  String? _currentUserId;
  UserModel? _currentUser;

  // Tambahkan di dalam class _NonTacticalWOPageState
  final List<String> statusList = [
    'Close',
    'WShutt',
    'WMatt',
    'Inprogress',
    'Reschedule',
  ];

  String? normalizeStatus(String? status) {
    return StatusUtils.normalizeStatus(status);
  }

  List<String> anggotaUsernames = [];

  @override
  void initState() {
    super.initState();
    _getCurrentUser();
    _loadAnggotaUsernames();
    _loadSavedData();
    _loadFromFirebase();
  }

  Future<void> _getCurrentUser() async {
    final user = _auth.currentUser;
    if (user != null) {
      _currentUserId = user.uid;
      _currentUser = await _authService.getCurrentUserData();
      print('Current User: ${_currentUser?.username} (${_currentUser?.role})');
    }
    setState(() {});
  }

  Future<void> _loadAnggotaUsernames() async {
    final users = await _authService.getAllUsers();
    setState(() {
      anggotaUsernames = users
        .where((u) => u.role.toLowerCase() != 'admin')
        .map((u) => u.username)
        .toList();
    });
  }

  // Load data from Firebase
  Future<void> _loadFromFirebase() async {
    if (_currentUserId == null) return;

    setState(() {
      isSyncingFirebase = true;
    });

    try {
      print('🔄 Loading Non-Tactical WO from Firebase...');
      // Ambil SEMUA dokumen dari koleksi nontactical_work_order
      final snapshot = await _firestore.collection('nontactical_work_order').get();

      Map<String, List<Map<String, dynamic>>> firebaseData = {
        'Common': [],
        'Boiler': [],
        'Turbin': [],
      };

      for (var doc in snapshot.docs) {
        final data = doc.data();
        final category = data['category'] ?? 'Common';
        if (firebaseData.containsKey(category)) {
          firebaseData[category]!.add(Map<String, dynamic>.from(data));
        }
      }

      // Sort by 'no' field jika ada
      firebaseData.forEach((category, workOrders) {
        workOrders.sort((a, b) => (a['no'] ?? 0).compareTo(b['no'] ?? 0));
      });

      setState(() {
        categorizedWorkOrders = firebaseData;
      });

      print('✅ Non-Tactical WO loaded successfully: ${firebaseData.length} categories');
      _recalculateStatusCount();

      // Update status count in Firestore to ensure consistency
          await _firestore
              .collection('status_counts')
              .doc('stat_nontactical')
          .set({
        'close': statusCount['Close'],
        'wshutt': statusCount['WShutt'],
        'wmatt': statusCount['WMatt'],
        'inprogress': statusCount['Inprogress'],
        'reschedule': statusCount['Reschedule'],
        'pilih_status': statusCount['Pilih Status'], // Tambahkan status yang belum dipilih
        'lastupdated': FieldValue.serverTimestamp(),
      });

      // Load status counts
      final statusSnapshot =
          await _firestore.collection('status_counts').doc('stat_nontactical').get();

      if (statusSnapshot.exists) {
        final data = statusSnapshot.data() as Map<String, dynamic>;
        setState(() {
          statusCount = {
            'Close': data['close'] ?? 0,
            'WShutt': data['wshutt'] ?? 0,
            'WMatt': data['wmatt'] ?? 0,
            'Inprogress': data['inprogress'] ?? 0,
            'Reschedule': data['reschedule'] ?? 0,
            'Pilih Status': data['pilih_status'] ?? 0, // Tambahkan status yang belum dipilih
          };
        });
      }
    } catch (e) {
      print('Error loading from Firebase: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error loading from Firebase: $e'),
          backgroundColor: Colors.orange,
        ),
      );
    } finally {
      setState(() {
        isSyncingFirebase = false;
      });
    }
  }

  // Save to Firebase and update status counts
  // This function ensures that the pie chart data is always synchronized with the table data
  Future<void> _saveToFirebase() async {
    if (_currentUserId == null || !(_currentUser?.isAdmin == true)) return;

    try {
      // Recalculate status count from current data to ensure accuracy
      _recalculateStatusCount();

      Map<String, dynamic> nontacticalData = {};
      int counter = 0;
      
      categorizedWorkOrders.forEach((category, workOrders) {
        for (var wo in workOrders) {
          if (wo['wo'].toString().trim().isNotEmpty) {
            counter++;
            nontacticalData['wo_$counter'] = {
              'category': category,
              'no': wo['no'],
              'wo': wo['wo'],
              'desc': wo['desc'],
              'pic': wo['pic'],
              'status': wo['status'],
              'photo': wo['photo'],
              'photoPath': wo['photoPath'],
              'photoData': wo['photoData'],
              'timestamp': wo['timestamp'],
              'assignedTo': wo['pic'], // PIC = assignedTo
              'jenis_wo': 'Non Tactical',
              'date': wo['date'] ?? DateTime.now().toIso8601String().split('T')[0],
            };
          }
        }
      });
      
      await _firestore
          .collection('nontactical_work_order')
          .doc('nontactical')
          .set(nontacticalData);

      // Save status counts with recalculated data
      await _firestore
          .collection('status_counts')
          .doc('stat_nontactical')
          .set({
        'close': statusCount['Close'],
        'wshutt': statusCount['WShutt'],
        'wmatt': statusCount['WMatt'],
        'inprogress': statusCount['Inprogress'],
        'reschedule': statusCount['Reschedule'],
        'pilih_status': statusCount['Pilih Status'], // Tambahkan status yang belum dipilih
        'lastupdated': FieldValue.serverTimestamp(),
      });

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
        // isSyncingFirebase = false; // Removed as per edit hint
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
              'jenis_wo': 'Non Tactical',
              'pic': wo['pic'],
              'assignedTo': wo['pic'], // PIC = assignedTo
              'category': category,
              'photoData': wo['photoData'],
              'date':
                  wo['date'] ?? DateTime.now().toIso8601String().split('T')[0],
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
      final savedData = prefs.getString('nontactical_work_order');

      if (savedData != null) {
        final Map<String, dynamic> decodedData = json.decode(savedData);
        setState(() {
          categorizedWorkOrders = decodedData.map(
            (key, value) => MapEntry(
              key,
              List<Map<String, dynamic>>.from(
                value.map((item) => Map<String, dynamic>.from(item)),
              ),
            ),
          );
        });
        _recalculateStatusCount();
      }
    } catch (e) {
      print('Error loading saved data: $e');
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
        if (_currentUser?.role.toLowerCase() == 'karyawan') {
          final pic = wo['pic']?.toString().toLowerCase() ?? '';
          final username = _currentUser?.username.toLowerCase() ?? '';
          shouldCount = pic == username;
        }
        
        // Hitung semua WO yang memiliki deskripsi atau WO number dan sesuai filter
        if ((wo['wo'].toString().trim().isNotEmpty || wo['desc'].toString().trim().isNotEmpty) && shouldCount) {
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

    print('Total work orders (nontactical): $totalWorkOrders');
    print('Status count (nontactical): $newStatusCount');

    setState(() {
      statusCount = newStatusCount;
    });
  }

  Future<void> _saveData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'nontactical_work_orders',
        json.encode(categorizedWorkOrders),
      );

      await _saveToHistory();
      await _saveToFirebase();
    } catch (e) {
      print('Error saving data: $e');
    }
  }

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
              'typeWO': wo['typeWO'],
              'pic': wo['pic'],
              'status': wo['status'],
              'hasPhoto': wo['photo'],
              'photoData': wo['photoData'],
              'timestamp': wo['timestamp'] ?? DateTime.now().toIso8601String(),
              'type': 'Non Tactical',
              'date':
                  wo['date'] ?? DateTime.now().toIso8601String().split('T')[0],
              'assignedTo': wo['pic'],
            };

            bool exists = false;
            for (int i = 0; i < historyList.length; i++) {
              try {
                final decoded = json.decode(historyList[i]);
                if (decoded['workOrder'] == wo['wo'] &&
                    decoded['type'] == 'Non Tactical') {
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
    } catch (e) {
      print('Error saving to history: $e');
    }
  }

  Widget _buildPieChart() {
    final colors = {
      'Close': Colors.green,
      'WShutt': Colors.orange,
      'WMatt': Colors.yellow,
      'Inprogress': Colors.blue,
      'Reschedule': Colors.red,
      'Pilih Status': Colors.grey, // Tambahkan warna untuk status yang belum dipilih
    };

    final validEntries =
        statusCount.entries.where((entry) => entry.value > 0).toList();

    if (validEntries.isEmpty) {
      return Center(
        child: Text(
          'Belum ada data status',
          style: TextStyle(fontSize: 16, color: Colors.grey),
        ),
      );
    }

    // Tampilkan diagram dan legend di samping (sejajar)
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 2,
          child: PieChart(
            PieChartData(
              sections: validEntries.map((entry) {
                final double value = entry.value.toDouble();
                return PieChartSectionData(
                  color: colors[entry.key] ?? Colors.grey,
                  value: value,
                  title: '${entry.key}\n(${entry.value})',
                  radius: 60,
                  titleStyle: TextStyle(
                    fontSize: 10,
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                );
              }).toList(),
              centerSpaceRadius: 40,
              sectionsSpace: 2,
            ),
          ),
        ),
        SizedBox(width: 20),
        Expanded(
          flex: 1,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                margin: EdgeInsets.only(bottom: 16),
                padding: EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.blue.shade50,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: Colors.blue.shade200),
                ),
                child: Row(
                  children: [
                    Icon(Icons.work, size: 16, color: Colors.blue.shade700),
                    SizedBox(width: 8),
                    Text(
                      'Total: ${statusCount.values.fold(0, (sum, count) => sum + count)} pekerjaan',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.blue.shade700,
                      ),
                    ),
                  ],
                ),
              ),
              ...colors.keys.map((status) => Row(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: colors[status],
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      status,
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                    ),
                  ),
                  Text(
                    '${statusCount[status] ?? 0}',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey.shade800),
                  ),
                ],
              )).toList(),
            ],
          ),
        ),
      ],
    );
  }

  // Hapus fungsi _pickFile, _readExcelFile, _buildDateFilter, _selectDate

  // Update status and recalculate status count to keep pie chart synchronized
  void _updateStatus(String kategori, int index, String? newStatus) {
    setState(() {
      categorizedWorkOrders[kategori]![index]['status'] = newStatus;
    });
    // Recalculate status count setelah update status
    _recalculateStatusCount();
    // Tidak ada update ke Firestore di sini!
  }

  void _uploadPhoto(String kategori, int index) async {
    final row = categorizedWorkOrders[kategori]![index];
    final picName = row['pic']?.toString().toLowerCase() ?? '';
    final username = _currentUser?.username.toLowerCase() ?? '';
    final isMyTask = picName == username;
    final isEmptyRow = row['wo'].toString().trim().isEmpty;

    // Validasi izin
    if (!isEmptyRow && !isMyTask && !(_currentUser?.isAdmin == true)) {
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

      final XFile? image = await ImagePicker().pickImage(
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
    final picName = row['pic']?.toString().toLowerCase() ?? '';
    final username = _currentUser?.username.toLowerCase() ?? '';

    if (picName != username && !(_currentUser?.isAdmin == true)) {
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
    final picName = row['pic']?.toString().toLowerCase() ?? '';
    final username = _currentUser?.username.toLowerCase() ?? '';
    final isMyTask = picName == username;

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
                    if (isMyTask || _currentUser?.isAdmin == true) ...[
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
    // Only admin can add new rows
    if (!(_currentUser?.isAdmin == true)) return;

    final list = categorizedWorkOrders[kategori]!;
    if (list.isEmpty) return;

    final last = list.last;

    if (last['wo'].toString().trim().isNotEmpty &&
        last['desc'].toString().trim().isNotEmpty &&
        last['pic'].toString().trim().isNotEmpty) {
      setState(() {
        list.add({
          'no': list.length + 1,
          'wo': '',
          'desc': '',
          'typeWO': '',
          'pic': '',
          'status': null,
          'photo': false,
          'photoPath': null,
          'photoData': null,
          'timestamp': DateTime.now().toIso8601String(),
          'assignedTo': '',
          'jenis_wo': 'Non Tactical',
          'date': DateTime.now().toIso8601String().split('T')[0],
        });
      });
      await _saveData();
    }
  }

  void _updateRowData(
    String kategori,
    int index,
    String field,
    String value,
  ) async {
    // Only admin can edit task data
    if (!(_currentUser?.isAdmin == true)) return;

      setState(() {
      categorizedWorkOrders[kategori]![index][field] = value;
      categorizedWorkOrders[kategori]![index]['timestamp'] =
            DateTime.now().toIso8601String();

      // Update assignedTo when PIC is changed
      if (field == 'pic') {
        categorizedWorkOrders[kategori]![index]['assignedTo'] = value;
    }
    });

    _checkAndAddNewRow(kategori);
    _recalculateStatusCount(); // Recalculate status count setelah update data
    await _saveData();
  }

  // Date filter functions
  // Hapus fungsi _selectDate

  Widget _buildTable(String kategori) {
    // Filter: hanya tampilkan baris yang ada isinya
    final originalList = categorizedWorkOrders[kategori]!;
    
    // Filter data berdasarkan role dan PIC untuk karyawan
    List<Map<String, dynamic>> filteredOriginalList = [];
    if (_currentUser?.role.toLowerCase() == 'karyawan') {
      // Karyawan hanya lihat tugas yang PIC nya sesuai dengan username mereka
      filteredOriginalList = originalList.where((row) {
        final pic = row['pic']?.toString().toLowerCase() ?? '';
        final username = _currentUser?.username.toLowerCase() ?? '';
        return pic == username || 
               (row['wo']?.toString().trim().isEmpty ?? true) ||
               (row['desc']?.toString().trim().isEmpty ?? true) ||
               (row['pic']?.toString().trim().isEmpty ?? true);
      }).toList();
    } else {
      // Admin, supervisor, gudang bisa lihat semua
      filteredOriginalList = List.from(originalList);
    }
    
    final list = filteredOriginalList
      .where((row) =>
        (row['wo']?.toString().trim().isNotEmpty ?? false) ||
        (row['desc']?.toString().trim().isNotEmpty ?? false) ||
        (row['pic']?.toString().trim().isNotEmpty ?? false)
      ).toList();
    // Tambahkan baris input hanya jika ada data dan baris terakhir sudah terisi
    if (filteredOriginalList.isNotEmpty && filteredOriginalList.last['wo'].toString().trim().isNotEmpty) {
      list.add({
        'no': filteredOriginalList.length + 1,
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
        'jenis_wo': 'Non Tactical',
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.green.shade50,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.green.shade200),
          ),
          child: Row(
            children: [
              Icon(Icons.work, color: Colors.green.shade700),
              SizedBox(width: 8),
              Text(
                  '$kategori (${list.where((item) => item['wo'].toString().trim().isNotEmpty).length} items)',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: Colors.green.shade700,
                  ),
              ),
            ],
          ),
        ),
        SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingRowColor: WidgetStateProperty.all(Colors.green.shade100),
            headingTextStyle: TextStyle(
              color: Colors.green.shade800,
              fontWeight: FontWeight.bold,
            ),
            dataRowHeight: 60,
            columns: const [
              DataColumn(label: Text('No')),
              DataColumn(label: Text('Work Order')),
              DataColumn(label: Text('Deskripsi')),
              DataColumn(label: Text('Tipe WO')),
              DataColumn(label: Text('PIC')),
              DataColumn(label: Text('Status')),
              DataColumn(label: Text('Foto')),
            ],
            rows: List.generate(list.length, (index) {
              final row = list[index];
              final isEmptyRow = row['wo'].toString().trim().isEmpty;
              final isLastRow = index == list.length - 1;
              final picName = row['pic']?.toString().toLowerCase() ?? '';
              final username = _currentUser?.username.toLowerCase() ?? '';
              final isMyTask = picName == username;
              return DataRow(
                color: WidgetStateProperty.resolveWith<Color?>((Set<WidgetState> states) {
                  if (isEmptyRow) return Colors.grey.shade50;
                  return null;
                }),
                cells: [
                  DataCell(Text('${row['no'] ?? (index + 1)}')),
                  DataCell(
                    isEmptyRow && isLastRow
                      ? SizedBox(
                          width: 120,
                          child: TextFormField(
                            initialValue: row['wo']?.toString() ?? '',
                            decoration: InputDecoration(
                              border: InputBorder.none,
                              hintText: 'WO-001',
                              hintStyle: TextStyle(color: Colors.grey.shade400),
                            ),
                            onChanged: (val) => _updateRowData(kategori, index, 'wo', val),
                          ),
                        )
                      : Text(row['wo']?.toString() ?? ''),
                  ),
                  DataCell(
                    isEmptyRow && isLastRow
                      ? SizedBox(
                          width: 200,
                          child: TextFormField(
                            initialValue: row['desc']?.toString() ?? '',
                            decoration: InputDecoration(
                              border: InputBorder.none,
                              hintText: 'Deskripsi pekerjaan...',
                              hintStyle: TextStyle(color: Colors.grey.shade400),
                            ),
                            maxLines: 2,
                            onChanged: (val) => _updateRowData(kategori, index, 'desc', val),
                          ),
                        )
                      : Text(row['desc']?.toString() ?? ''),
                  ),
                  DataCell(
                    isEmptyRow && isLastRow
                      ? SizedBox(
                          width: 100,
                          child: TextFormField(
                            initialValue: row['typeWO']?.toString() ?? '',
                            decoration: InputDecoration(
                              border: InputBorder.none,
                              hintText: 'Type WO',
                              hintStyle: TextStyle(color: Colors.grey.shade400),
                            ),
                            onChanged: (val) => _updateRowData(kategori, index, 'typeWO', val),
                          ),
                        )
                      : Text(row['typeWO']?.toString() ?? ''),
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
                        onChanged: (isEmptyRow || (_currentUser?.isAdmin ?? false))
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
                        onChanged: isEmptyRow ? null : (val) => _updateStatus(kategori, index, val),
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
                            (row['photo'] ?? false) ? Icons.check_circle : Icons.cancel,
                            color: (row['photo'] ?? false) ? Colors.green : Colors.red,
                            size: 20,
                          ),
                          SizedBox(width: 4),
                          // Tombol utama untuk foto (upload/lihat/ganti)
                          IconButton(
                            icon: Icon(
                              (row['photo'] ?? false) ? Icons.photo : Icons.camera_alt,
                              size: 20,
                              color: (row['photo'] ?? false) ? Colors.green : Colors.grey,
                            ),
                            onPressed: (isEmptyRow || isMyTask || (_currentUser?.isAdmin == true)) 
                              ? ((row['photo'] ?? false)
                                  ? () => _showPhotoPreview(kategori, index)  // Jika ada foto, tampilkan preview
                                  : () => _uploadPhoto(kategori, index))      // Jika tidak ada foto, upload
                              : null,
                            tooltip: (row['photo'] ?? false) ? 'Lihat/Ganti Foto' : 'Upload Foto',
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
    );
  }

  @override
  Widget build(BuildContext context) {
    if (isSyncingFirebase) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 1,
        title: Text(
            'Non Tactical WO${_currentUser != null ? ' - ' + _currentUser!.role.toUpperCase() : ''}',
          style: TextStyle(
            color: Colors.green.shade700,
            fontWeight: FontWeight.bold,
          ),
        ),
        iconTheme: IconThemeData(color: Colors.green.shade700),
        actions: [
            Builder(
              builder: (context) => IconButton(
                icon: Icon(Icons.menu, color: Colors.green.shade700),
                onPressed: () => Scaffold.of(context).openEndDrawer(),
              ),
            ),
          ],
        ),
        endDrawer: AppDrawer(),
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (_currentUser == null) {
      return Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 1,
        title: Text(
          'Non Tactical WO - ${_currentUser != null ? _currentUser!.role.toUpperCase() : ''}',
          style: TextStyle(
              color: Colors.green.shade700,
            fontWeight: FontWeight.bold,
          ),
        ),
        iconTheme: IconThemeData(color: Colors.green.shade700),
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
                  icon: Icon(Icons.menu, color: Colors.green.shade700),
                  onPressed: () => Scaffold.of(context).openEndDrawer(),
                ),
          ),
        ],
      ),
      endDrawer: AppDrawer(),
      body: Padding(
              padding: const EdgeInsets.all(16.0),
              child: ListView(
                children: [
            // Bagian upload file Excel dan filter tanggal dihapus sesuai permintaan

            // Info for Members
            if (!_currentUser!.isAdmin) ...[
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
                            'Halo ${_currentUser!.username}!',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Colors.blue.shade700,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Anda hanya dapat melihat dan mengelola task PAM yang ditugaskan kepada Anda',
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

            // Pie Chart Section
                    Container(
                      padding: EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.green.shade50,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.green.shade200),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Status Work Orders',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 18,
                                  color: Colors.green.shade700,
                                ),
                              ),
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
                          SizedBox(height: 16),
                                            SizedBox(height: 300, child: _buildPieChart()),
                        ],
                      ),
                    ),
          ],
        ),
      ),
    );
  }

  Color _getStatusColor(String status) {
    switch (status) {
      case 'Close':
        return Colors.green;
      case 'WShutt':
        return Colors.orange;
      case 'WMatt':
        return Colors.yellow.shade700;
      case 'Inprogress':
        return Colors.blue;
      case 'Reschedule':
        return Colors.red;
      case 'Pilih Status':
        return Colors.grey;
      default:
        return Colors.grey;
    }
  }
}
