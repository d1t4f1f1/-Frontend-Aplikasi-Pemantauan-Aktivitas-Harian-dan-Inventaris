// Halaman Pengambilan Barang - Buat catat dan kelola pengambilan barang dari persediaan
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart'; // Buat simpan data lokal
import 'dart:convert';
import 'drawer.dart'; // Drawer navigasi
import '../widgets/scrollable_data_table.dart';
import 'dart:typed_data';
import 'file_saver.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import '../services/auth_service.dart'; // Service auth
import '../models/user_model.dart'; // Model user
import 'package:excel/excel.dart' as excel; // Buat export Excel
import '../services/persediaan_service.dart'; // Service persediaan
import 'package:cloud_firestore/cloud_firestore.dart'; // Firestore
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import '../utils/web_download_helper.dart';
import 'package:open_file/open_file.dart';

class PengambilanPage extends StatefulWidget {
  const PengambilanPage({super.key});

  @override
  _PengambilanPageState createState() => _PengambilanPageState();
}

class _PengambilanPageState extends State<PengambilanPage> {
  List<Map<String, dynamic>> items = []; // Data pengambilan
  List<Map<String, dynamic>> persediaanData = []; // Data persediaan
  bool isEditing = false; // Mode edit
  bool isLoading = true; // Loading state
  final AuthService _authService = AuthService(); // Service auth
  final PersediaanService _persediaanService = PersediaanService(); // Service persediaan
  UserModel? _currentUser; // Data user login

  @override
  void initState() {
    super.initState();
    _initializeData(); // Ambil data awal
  }

  // Inisialisasi data user, pengambilan, dan persediaan
  Future<void> _initializeData() async {
    try {
      _currentUser = await _authService.getCurrentUserData();
      await _loadSavedData();
      await _loadPersediaanData();
      if (mounted) {
        setState(() {
          isLoading = false;
        });
      }
    } catch (e) {
      print('Error initializing data: $e');
      if (mounted) {
        setState(() {
          isLoading = false;
        });
      }
    }
  }

  // Refresh data dari Firestore
  Future<void> _refreshData() async {
    setState(() {
      isLoading = true;
    });
    await _loadSavedData();
    await _loadPersediaanData();
    setState(() {
      isLoading = false;
    });
  }

  // Tambah baris awal kalau data kosong
  void _addInitialRow() {
    if (items.isEmpty) {
      items.add({
        'no': 1,
        'tanggal': DateTime.now().toIso8601String().split('T')[0],
        'stockCode': '',
        'noPO': '',
        'deskripsi': '',
        'jumlah': '',
        'persediaan': '',
        'namaPengambil': '',
        'noWO': '',
        'statusPicking': '',
        'docId': '',
      });
    }
  }

  // Ambil data pengambilan dari Firestore
  Future<void> _loadSavedData() async {
    try {
      print('Loading pengambilan data from Firestore...');
      final snapshot = await FirebaseFirestore.instance
          .collection('pengambilan_barang')
          .orderBy('tanggal', descending: true)
          .get();
      
      if (snapshot.docs.isNotEmpty) {
        List<Map<String, dynamic>> firestoreData = [];
        for (int i = 0; i < snapshot.docs.length; i++) {
          final doc = snapshot.docs[i];
          final data = doc.data();
          data['docId'] = doc.id; // Tambah docId
          data['no'] = i + 1; // Tambah nomor urut
          firestoreData.add(data);
        }
        
        setState(() {
          items = firestoreData;
        });
        print('Loaded ${items.length} pengambilan records from Firestore');
      } else {
        print('No pengambilan data found in Firestore');
        _addInitialRow();
      }
    } catch (e) {
      print('Error loading pengambilan data from Firestore: $e');
      // Fallback ke local storage jika Firestore error
      final prefs = await SharedPreferences.getInstance();
      final savedData = prefs.getString('pengambilan_data');
      if (savedData != null) {
        setState(() {
          items = List<Map<String, dynamic>>.from(json.decode(savedData));
        });
      }
      if (items.isEmpty) {
        _addInitialRow();
      }
    }
  }

  // Simpan data pengambilan ke local storage (backup)
  Future<void> _saveData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('pengambilan_data', json.encode(items));
    } catch (e) {
      print('Error saving to local storage: $e');
    }
  }

  // Ambil data persediaan dari Firestore
  Future<void> _loadPersediaanData() async {
    try {
      print('Loading persediaan data from Firestore...');
      final snapshot = await FirebaseFirestore.instance
          .collection('persediaan_barang')
          .get();
      
      if (snapshot.docs.isNotEmpty) {
        List<Map<String, dynamic>> firestoreData = [];
        for (var doc in snapshot.docs) {
          final data = doc.data();
          firestoreData.add(data);
        }
        
        setState(() {
          persediaanData = firestoreData;
        });
        print('Loaded ${persediaanData.length} persediaan records from Firestore');
      } else {
        print('No persediaan data found in Firestore');
        // Fallback ke local storage
        final prefs = await SharedPreferences.getInstance();
        final savedData = prefs.getString('persediaan_data');
        if (savedData != null) {
          setState(() {
            persediaanData = List<Map<String, dynamic>>.from(json.decode(savedData));
          });
        }
      }
    } catch (e) {
      print('Error loading persediaan data from Firestore: $e');
      // Fallback ke local storage jika Firestore error
      final prefs = await SharedPreferences.getInstance();
      final savedData = prefs.getString('persediaan_data');
      if (savedData != null) {
        setState(() {
          persediaanData = List<Map<String, dynamic>>.from(json.decode(savedData));
        });
      }
    }
  }

  // Simpan data pengambilan ke Firestore
  Future<void> savePengambilanToFirestore(Map<String, dynamic> data) async {
    String? docId = data['docId'];
    if (docId == null || docId.isEmpty) {
      final docRef = await FirebaseFirestore.instance.collection('pengambilan_barang').add(data);
      data['docId'] = docRef.id;
    } else {
      await FirebaseFirestore.instance.collection('pengambilan_barang').doc(docId).set(data, SetOptions(merge: true));
    }
  }

  // Hapus data pengambilan dari Firestore
  Future<void> deletePengambilanFromFirestore(String? docId) async {
    if (docId == null || docId.isEmpty) return;
    await FirebaseFirestore.instance.collection('pengambilan_barang').doc(docId).delete();
  }

  // Tambah baris baru
  void _addRow() {
    setState(() {
      final newRow = {
        'no': items.length + 1,
        'tanggal': DateTime.now().toIso8601String().split('T')[0],
        'stockCode': '',
        'noPO': '',
        'deskripsi': '',
        'jumlah': '',
        'persediaan': '',
        'namaPengambil': '',
        'noWO': '',
        'statusPicking': '',
        'docId': '',
      };
      items.add(newRow);
      savePengambilanToFirestore(newRow);
    });
    _saveData();
  }

  // Hapus baris
  void _deleteRow(int index) async {
    if (items.length > 1) {
      final docId = items[index]['docId'];
      await deletePengambilanFromFirestore(docId);
      setState(() {
        items.removeAt(index);
        for (int i = 0; i < items.length; i++) {
          items[i]['no'] = i + 1;
        }
      });
      _saveData();
    }
  }

  // Update field di tabel
  void _updateField(int index, String field, String value) async {
    setState(() {
      items[index][field] = value;
      
      // Auto fill data ketika deskripsi, stock code, atau noPO dipilih
      if (field == 'deskripsi' || field == 'stockCode' || field == 'noPO') {
        final selectedItem = persediaanData.firstWhere(
          (item) =>
            item['deskripsiMaterial'] == items[index]['deskripsi'] ||
            item['stockCode'] == items[index]['stockCode'] ||
            item['noPO'] == items[index]['noPO'],
          orElse: () => {},
        );
        if (selectedItem.isNotEmpty) {
          items[index]['stockCode'] = selectedItem['stockCode'] ?? '';
          items[index]['noPO'] = selectedItem['noPO'] ?? '';
          items[index]['deskripsi'] = selectedItem['deskripsiMaterial'] ?? '';
          items[index]['persediaan'] = selectedItem['jumlahTersedia']?.toString() ?? '';
        }
      }
      
      // Auto update persediaan ketika jumlah berubah
      if (field == 'jumlah') {
        final jumlah = int.tryParse(value) ?? 0;
        final persediaanAwal = int.tryParse(items[index]['persediaan'] ?? '0') ?? 0;
        final selectedItem = persediaanData.firstWhere(
          (item) =>
            item['deskripsiMaterial'] == items[index]['deskripsi'] ||
            item['stockCode'] == items[index]['stockCode'] ||
            item['noPO'] == items[index]['noPO'],
          orElse: () => {},
        );
        final stokAsli = int.tryParse(selectedItem['jumlahTersedia']?.toString() ?? '0') ?? persediaanAwal;
        final newPersediaan = (stokAsli - jumlah).clamp(0, stokAsli);
        items[index]['persediaan'] = newPersediaan.toString();
      }
    });
    await savePengambilanToFirestore(items[index]);

    // Auto add new row kalau ini baris terakhir dan sudah diisi
    if (index == items.length - 1 && value.isNotEmpty) {
      _addRow();
    }

    // Debounce save biar nggak terlalu sering
    Future.delayed(Duration(milliseconds: 500), () {
      if (mounted) {
    _saveData();
      }
    });

    // Update stok Firestore kalau field == 'jumlah'
    if (field == 'jumlah') {
      final jumlah = int.tryParse(value) ?? 0;
      // Ambil stok asli dari Firestore dengan exact match
      Map<String, dynamic>? selectedItem;
      if ((items[index]['stockCode'] ?? '').isNotEmpty) {
        selectedItem = await _persediaanService.getPersediaanByStockCode(items[index]['stockCode']);
      } else if ((items[index]['deskripsi'] ?? '').isNotEmpty) {
        selectedItem = await _persediaanService.getPersediaanByDeskripsi(items[index]['deskripsi']);
      } else {
        selectedItem = null;
      }
      if (selectedItem == null || selectedItem['id'] == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Data persediaan tidak ditemukan!'),
            backgroundColor: Colors.red,
          ),
        );
        setState(() {
          items[index]['jumlah'] = '';
          items[index]['persediaan'] = '';
        });
        return;
      }
      final stokAsli = int.tryParse(selectedItem['jumlahTersedia']?.toString() ?? '0') ?? 0;
      if (jumlah > stokAsli) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Stok tidak cukup!'),
            backgroundColor: Colors.red,
          ),
        );
        setState(() {
          items[index]['jumlah'] = '';
          items[index]['persediaan'] = stokAsli.toString();
        });
        return;
      }
      final newPersediaan = stokAsli - jumlah;
      // Update stok di Firestore
      await _persediaanService.updateJumlahTersedia(selectedItem['id'], newPersediaan);
      // Update state lokal setelah sukses
      setState(() {
        items[index]['persediaan'] = newPersediaan.toString();
      });
      // Refresh data persediaan dari Firestore agar sinkron
      await _loadPersediaanData();
    }
  }

  // Export data ke Excel (Web & Android)
  Future<void> _downloadExcel() async {
    try {
      var excelFile = excel.Excel.createExcel();
      var sheet = excelFile['Sheet1'];

      // TITLE - PENGAMBILAN BARANG DATA
      sheet.appendRow(['PENGAMBILAN BARANG DATA']);
      sheet.appendRow([]); // Spacing
      
      sheet.appendRow([
        'No.',
        'Tanggal',
        'Stock Code',
        'No. PO',
        'Deskripsi Material',
        'Jumlah',
        'Persediaan',
        'Nama Pengambil',
        'No. WO (Dipasang di..)',
        'Status Picking Slip',
      ]);

      for (var item in items) {
        if (item['stockCode'].toString().isNotEmpty ||
            item['deskripsi'].toString().isNotEmpty) {
          sheet.appendRow([
            item['no'],
            item['tanggal'],
            item['stockCode'],
            item['noPO'],
            item['deskripsi'],
            item['jumlah'],
            item['persediaan'],
            item['namaPengambil'],
            item['noWO'],
            item['statusPicking'],
          ]);
        }
      }

      final List<int>? rawBytes = excelFile.encode();
      if (rawBytes == null) {
        throw Exception('Excel file encoding failed');
      }

      final Uint8List fileBytes = Uint8List.fromList(rawBytes);
      final fileName =
          'Pengambilan_Barang_${DateTime.now().millisecondsSinceEpoch}.xlsx';

      if (kIsWeb) {
        // Untuk Web
        saveExcelFileWebHelper(fileBytes, fileName);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('File berhasil diunduh'),
            backgroundColor: Colors.green,
          ),
        );
      } else {
        // Untuk Android
        await _downloadExcelAndroid(fileBytes, fileName);
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: ${e.toString()}'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  // Fungsi untuk download Excel di Android
  Future<void> _downloadExcelAndroid(Uint8List fileBytes, String fileName) async {
    try {
      // Request permission storage dengan pendekatan yang lebih modern
      var status = await Permission.storage.status;
      if (!status.isGranted) {
        status = await Permission.storage.request();
        if (!status.isGranted) {
          // Coba request permission yang lebih spesifik untuk Android 11+
          if (Platform.isAndroid) {
            status = await Permission.manageExternalStorage.request();
            if (!status.isGranted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Izin storage diperlukan untuk download file. Silakan berikan izin di Settings.'),
                  backgroundColor: Colors.orange,
                  duration: Duration(seconds: 5),
                  action: SnackBarAction(
                    label: 'Settings',
                    onPressed: () async {
                      await openAppSettings();
                    },
                  ),
                ),
              );
              return;
            }
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Izin storage diperlukan untuk download file'),
                backgroundColor: Colors.orange,
              ),
            );
            return;
          }
        }
      }

      // Dapatkan directory untuk menyimpan file dengan pendekatan yang lebih kompatibel
      Directory? directory;
      if (Platform.isAndroid) {
        // Coba gunakan Downloads directory terlebih dahulu
        try {
          directory = Directory('/storage/emulated/0/Download');
          if (!await directory.exists()) {
            directory = await getExternalStorageDirectory();
          }
        } catch (e) {
          directory = await getExternalStorageDirectory();
        }
        
        // Fallback ke app documents directory jika external storage tidak tersedia
        if (directory == null || !await directory.exists()) {
          directory = await getApplicationDocumentsDirectory();
        }
      } else {
        directory = await getApplicationDocumentsDirectory();
      }

      if (directory == null) {
        throw Exception('Tidak dapat mengakses directory storage');
      }

      // Pastikan directory ada
      if (!await directory.exists()) {
        await directory.create(recursive: true);
      }

      // Buat file Excel dengan nama yang unik
      final file = File('${directory.path}/$fileName');
      await file.writeAsBytes(fileBytes);

      // Verifikasi file berhasil dibuat
      if (!await file.exists()) {
        throw Exception('File gagal dibuat');
      }

      // Tampilkan notifikasi sukses yang lebih jelas
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(Icons.check_circle, color: Colors.white, size: 20),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'File Excel berhasil dibuat!\n${file.path}',
                  style: TextStyle(fontSize: 14),
                ),
              ),
            ],
          ),
          backgroundColor: Colors.green,
          duration: Duration(seconds: 8),
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.all(16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          action: SnackBarAction(
            label: 'Lihat File',
            textColor: Colors.white,
            onPressed: () {
              // Tampilkan dialog pilihan untuk user
              _showFileOptionsDialog(file, fileName);
            },
          ),
        ),
      );

      // Tampilkan dialog pilihan untuk user setelah delay singkat
      Future.delayed(Duration(milliseconds: 500), () {
        if (mounted) {
          _showFileOptionsDialog(file, fileName);
        }
      });

    } catch (e) {
      print('Error downloading Excel: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(Icons.error, color: Colors.white, size: 20),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Gagal download file: $e',
                  style: TextStyle(fontSize: 14),
                ),
              ),
            ],
          ),
          backgroundColor: Colors.red,
          duration: Duration(seconds: 5),
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.all(16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      );
    }
  }

  // Fungsi untuk menampilkan dialog pilihan file
  void _showFileOptionsDialog(File file, String fileName) {
    showDialog(
      context: context,
      barrierDismissible: false, // User harus memilih salah satu opsi
      builder: (BuildContext context) {
        return AlertDialog(
          title: Row(
            children: [
              Icon(Icons.file_download_done, color: Colors.green, size: 24),
              SizedBox(width: 10),
              Text('File Excel Siap!'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'File $fileName telah berhasil dibuat.',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 8),
              Text(
                'Lokasi: ${file.path}',
                style: TextStyle(fontSize: 12, color: Colors.grey[600]),
              ),
              SizedBox(height: 16),
              Text(
                'Apa yang ingin Anda lakukan?',
                style: TextStyle(fontSize: 14),
              ),
            ],
          ),
          actions: [
            ElevatedButton.icon(
              onPressed: () {
                Navigator.of(context).pop();
                // Buka file dengan aplikasi default
                OpenFile.open(file.path);
              },
              icon: Icon(Icons.open_in_new, size: 18),
              label: Text('Buka File'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.blue,
                foregroundColor: Colors.white,
              ),
            ),
            ElevatedButton.icon(
              onPressed: () async {
                Navigator.of(context).pop();
                // Share file menggunakan share_plus
                try {
                  await Share.shareXFiles(
                    [XFile(file.path)],
                    text: 'File Excel Pengambilan Barang - MONIKIN',
                    subject: 'Pengambilan Barang - MONIKIN',
                  );
                } catch (e) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Gagal membagikan file: $e'),
                      backgroundColor: Colors.red,
                    ),
                  );
                }
              },
              icon: Icon(Icons.share, size: 18),
              label: Text('Bagikan'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green,
                foregroundColor: Colors.white,
              ),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
              },
              child: Text('Tutup'),
            ),
          ],
        );
      },
    );
  }

  // Ganti mode edit/simpan
  void _toggleEditMode() {
    setState(() {
      if (isEditing) {
        _saveData();
      }
      isEditing = !isEditing;
    });
  }

  // Widget text field custom
  Widget _buildTextField(
    String value,
    Function(String) onChanged, {
    bool enabled = true,
    bool isPersediaan = false,
    bool isAutocomplete = false,
    String? fieldName, // Tambah parameter fieldName untuk identifikasi kolom
  }) {
    final isAdmin = _currentUser?.isAdmin ?? false;
    final isSupervisor = _currentUser?.isSupervisor ?? false;
    final isKaryawan = _currentUser?.role.toLowerCase() == 'karyawan';
    final isGudang = _currentUser?.role.toLowerCase() == 'gudang';
    final canEditPersediaan = isAdmin && isPersediaan;
    
    // Logic untuk menentukan apakah field bisa diedit
    bool canEdit = enabled && (isEditing || canEditPersediaan);
    
    // Khusus untuk kolom Status Picking Slip
    if (fieldName == 'statusPicking') {
      // Hanya role gudang yang bisa edit status picking slip
      canEdit = enabled && isEditing && isGudang;
    } else {
      // Role admin, supervisor, karyawan bisa edit semua kolom kecuali status picking slip
      canEdit = enabled && isEditing && (isAdmin || isSupervisor || isKaryawan);
    }
    
    if (isAutocomplete && canEdit) {
      return Autocomplete<String>(
        fieldViewBuilder: (context, textEditingController, focusNode, onFieldSubmitted) {
          return TextFormField(
            controller: textEditingController,
            focusNode: focusNode,
            decoration: InputDecoration(
              border: InputBorder.none,
              hintText: 'Pilih deskripsi material...',
              hintStyle: TextStyle(color: Colors.grey.shade400),
              contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              isDense: true,
            ),
            onChanged: onChanged,
          );
        },
        optionsBuilder: (TextEditingValue textEditingValue) {
          if (textEditingValue.text.isEmpty) {
            return persediaanData
                .take(10) // Limit to first 10 items
                .map((item) => item['deskripsiMaterial'].toString())
                .toList();
          }
          return persediaanData
              .where((item) => item['deskripsiMaterial'].toString().toLowerCase().contains(textEditingValue.text.toLowerCase()))
              .take(10) // Limit results to 10 items
              .map((item) => item['deskripsiMaterial'].toString())
              .toList();
        },
        onSelected: (String selection) {
          onChanged(selection);
        },
      );
    }
    
    return canEdit
        ? TextFormField(
          initialValue: value,
          decoration: InputDecoration(
            border: InputBorder.none,
            hintText: isPersediaan ? 'Set persediaan awal...' : 'Masukkan data...',
            hintStyle: TextStyle(color: Colors.grey.shade400),
            contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            isDense: true,
            filled: isPersediaan,
            fillColor: isPersediaan ? Colors.blue.shade50 : null,
          ),
          onChanged: onChanged,
        )
        : Container(
          padding: EdgeInsets.all(8),
          child: Text(
            value.isNotEmpty ? value : '-',
            style: TextStyle(
              fontSize: 14,
              color: isPersediaan && !isAdmin ? Colors.grey.shade600 : null,
            ),
          ),
        );
  }

  // Widget autocomplete custom buat persediaan
  Widget _buildPersediaanAutocomplete({
    required String value,
    required String label,
    required Function(Map<String, dynamic>) onSelected,
    required Future<List<Map<String, dynamic>>> Function(String) searchFn,
    bool enabled = true,
  }) {
    final isAdmin = _currentUser?.isAdmin ?? false;
    final isSupervisor = _currentUser?.isSupervisor ?? false;
    final isKaryawan = _currentUser?.role.toLowerCase() == 'karyawan';
    final isGudang = _currentUser?.role.toLowerCase() == 'gudang';
    
    // Role gudang tidak bisa edit kolom autocomplete (hanya bisa edit status picking slip)
    bool canEdit = enabled && isEditing && (isAdmin || isSupervisor || isKaryawan);
    
    if (!canEdit) {
      return Container(
        padding: EdgeInsets.all(8),
        child: Text(value.isNotEmpty ? value : '-', style: TextStyle(fontSize: 14)),
      );
    }
    return Autocomplete<Map<String, dynamic>>(
      displayStringForOption: (item) => item[label]?.toString() ?? '',
      optionsBuilder: (TextEditingValue textEditingValue) async {
        if (textEditingValue.text.isEmpty) return const [];
        final results = await searchFn(textEditingValue.text);
        return results;
      },
      fieldViewBuilder: (context, textEditingController, focusNode, onFieldSubmitted) {
        textEditingController.text = value;
        return TextFormField(
          controller: textEditingController,
          focusNode: focusNode,
          decoration: InputDecoration(
            border: InputBorder.none,
            hintText: 'Cari $label...',
            hintStyle: TextStyle(color: Colors.grey.shade400),
            contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            isDense: true,
          ),
        );
      },
      onSelected: onSelected,
        );
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading || _currentUser == null) {
      return Scaffold(
        appBar: AppBar(title: Text('Loading...')),
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: Text(
          'Pengambilan Barang',
          style: TextStyle(
            color: Colors.green.shade700,
            fontWeight: FontWeight.bold,
          ),
        ),
        iconTheme: IconThemeData(color: Colors.green.shade700),
        actions: [
          IconButton(
            icon: Icon(Icons.refresh),
            onPressed: _refreshData,
            tooltip: 'Refresh Data',
          ),
          IconButton(
            icon: Icon(isEditing ? Icons.save : Icons.edit),
            onPressed: _toggleEditMode,
            tooltip: isEditing ? 'Simpan' : 'Edit',
          ),
          Builder(
            builder:
                (context) => IconButton(
                  icon: Icon(Icons.menu, color: Colors.green.shade700),
                  onPressed: () => Scaffold.of(context).openEndDrawer(),
                ),
          ),
        ],
      ),
      endDrawer: const AppDrawer(),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            // Tombol aksi
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                ElevatedButton.icon(
                  onPressed: isEditing ? _addRow : null,
                  icon: Icon(Icons.add),
                  label: Text('Tambah Baris'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor:
                        isEditing ? Colors.green.shade700 : Colors.grey,
                    foregroundColor: Colors.white,
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: _downloadExcel,
                  icon: Icon(Icons.download),
                  label: Text('Export Excel'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green.shade700,
                    foregroundColor: Colors.white,
                  ),
                ),
              ],
            ),



            SizedBox(height: 16),

            // Data Table
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowColor: WidgetStateProperty.all(Colors.green.shade100),
                  headingTextStyle: TextStyle(
                    color: Colors.green.shade800,
                  fontWeight: FontWeight.bold,
                ),
                  dataRowHeight: 60,
                  columnSpacing: 16,
                columns: const [
                  DataColumn(label: Text('No.')),
                    DataColumn(label: Text('Tanggal')),
                    DataColumn(label: Text('Stock Code')),
                    DataColumn(label: Text('No. PO')),
                    DataColumn(label: Text('Deskripsi Material')),
                  DataColumn(label: Text('Jumlah')),
                    DataColumn(label: Text('Persediaan')),
                    DataColumn(label: Text('Nama Pengambil')),
                    DataColumn(label: Text('No. WO (Dipasang di..)')),
                    DataColumn(label: Text('Status Picking Slip')),
                  DataColumn(label: Text('Aksi')),
                ],
                rows: List.generate(items.length, (index) {
                  final row = items[index];
                  return DataRow(
                    cells: [
                      DataCell(Text('${row['no']}')),
                      DataCell(
                        _buildTextField(
                            row['tanggal'],
                            (val) => _updateField(index, 'tanggal', val),
                            fieldName: 'tanggal',
                          ),
                        ),
                        DataCell(
                          _buildPersediaanAutocomplete(
                            value: row['stockCode'] ?? '',
                            label: 'stockCode',
                            enabled: isEditing,
                            searchFn: _persediaanService.searchByStockCode,
                            onSelected: (item) {
                              setState(() {
                                items[index]['stockCode'] = item['stockCode'] ?? '';
                                items[index]['noPO'] = item['noPO'] ?? '';
                                items[index]['deskripsi'] = item['deskripsiMaterial'] ?? '';
                                items[index]['persediaan'] = item['jumlahTersedia']?.toString() ?? '';
                              });
                              _saveData();
                            },
                        ),
                      ),
                      DataCell(
                          _buildPersediaanAutocomplete(
                            value: row['noPO'] ?? '',
                            label: 'noPO',
                            enabled: isEditing,
                            searchFn: _persediaanService.searchByNoPO,
                            onSelected: (item) {
                              setState(() {
                                items[index]['stockCode'] = item['stockCode'] ?? '';
                                items[index]['noPO'] = item['noPO'] ?? '';
                                items[index]['deskripsi'] = item['deskripsiMaterial'] ?? '';
                                items[index]['persediaan'] = item['jumlahTersedia']?.toString() ?? '';
                              });
                              _saveData();
                            },
                          ),
                        ),
                        DataCell(
                          _buildPersediaanAutocomplete(
                            value: row['deskripsi'] ?? '',
                            label: 'deskripsiMaterial',
                            enabled: isEditing,
                            searchFn: _persediaanService.searchByDeskripsi,
                            onSelected: (item) {
                              setState(() {
                                items[index]['stockCode'] = item['stockCode'] ?? '';
                                items[index]['noPO'] = item['noPO'] ?? '';
                                items[index]['deskripsi'] = item['deskripsiMaterial'] ?? '';
                                items[index]['persediaan'] = item['jumlahTersedia']?.toString() ?? '';
                              });
                              _saveData();
                            },
                        ),
                      ),
                      DataCell(
                        _buildTextField(
                          row['jumlah'],
                          (val) => _updateField(index, 'jumlah', val),
                          fieldName: 'jumlah',
                        ),
                      ),
                      DataCell(
                          Container(
                            padding: EdgeInsets.all(8),
                            child: Text(
                              row['persediaan']?.toString() ?? '-',
                              style: TextStyle(fontSize: 14, color: Colors.grey.shade800),
                            ),
                          ),
                        ),
                        DataCell(
                        _buildTextField(
                            row['namaPengambil'],
                            (val) => _updateField(index, 'namaPengambil', val),
                            fieldName: 'namaPengambil',
                        ),
                      ),
                      DataCell(
                        _buildTextField(
                            row['noWO'],
                            (val) => _updateField(index, 'noWO', val),
                            fieldName: 'noWO',
                        ),
                      ),
                      DataCell(
                        _buildTextField(
                            row['statusPicking'],
                            (val) => _updateField(index, 'statusPicking', val),
                            fieldName: 'statusPicking',
                        ),
                      ),
                      DataCell(
                        isEditing && items.length > 1
                            ? IconButton(
                              icon: Icon(Icons.delete, color: Colors.red),
                              onPressed: () => _deleteRow(index),
                              tooltip: 'Hapus baris',
                            )
                            : SizedBox.shrink(),
                      ),
                    ],
                  );
                }),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
// Selesai, tinggal dipakai buat catat pengambilan barang
