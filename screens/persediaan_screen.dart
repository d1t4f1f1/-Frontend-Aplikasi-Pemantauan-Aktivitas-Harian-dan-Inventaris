// Halaman Persediaan Barang - Buat lihat, tambah, edit, dan export data stok barang
import 'package:flutter/material.dart';
import 'drawer.dart'; // Drawer navigasi
import '../services/auth_service.dart'; // Service auth
import '../services/persediaan_service.dart'; // Service persediaan
import '../models/user_model.dart'; // Model user
import 'dart:typed_data';
import 'file_saver.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:excel/excel.dart' as excel; // Buat export Excel
import 'package:image_picker/image_picker.dart'; // Buat ambil foto
import 'package:url_launcher/url_launcher.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import 'package:open_file/open_file.dart'; // Import OpenFile
import '../utils/web_download_helper.dart';

class PersediaanPage extends StatefulWidget {
  const PersediaanPage({super.key});

  @override
  _PersediaanPageState createState() => _PersediaanPageState();
}

class _PersediaanPageState extends State<PersediaanPage> {
  bool isEditing = false; // Mode edit
  bool isLoading = true; // Loading state
  final AuthService _authService = AuthService(); // Service auth
  final PersediaanService _persediaanService = PersediaanService(); // Service persediaan
  UserModel? _currentUser; // Data user login
  final ImagePicker _picker = ImagePicker(); // Buat ambil foto
  Uint8List? _selectedFotoData; // Data foto yang dipilih
  String? _selectedFotoUrl; // Link foto yang dipilih

  @override
  void initState() {
    super.initState();
    _initializeData(); // Ambil data awal
  }

  // Inisialisasi data user
  Future<void> _initializeData() async {
    try {
      _currentUser = await _authService.getCurrentUserData();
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

  // Tambah baris baru ke Firestore
  Future<void> _addRow() async {
    try {
      final newData = {
        'noPO': '',
        'stockCode': '',
        'deskripsiMaterial': '',
        'jumlahTersedia': '',
        'tanggalUpdate': DateTime.now().toIso8601String().split('T')[0],
        'satuan': '',
        'lokasiGudang': '',
        'keterangan': '',
      };
      
      await _persediaanService.addPersediaan(newData);
      
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Baris baru berhasil ditambahkan'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal menambah baris: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  // Hapus baris dari Firestore
  Future<void> _deleteRow(String id) async {
    try {
      await _persediaanService.deletePersediaan(id);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Data berhasil dihapus'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal menghapus data: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  // Update field di Firestore
  Future<void> _updateField(String id, String field, String value) async {
    try {
      final snapshot = await _persediaanService.getPersediaanStream().first;
      final item = snapshot.firstWhere((e) => e['id'] == id, orElse: () => {});
      if (item.isEmpty) return;
      final updatedData = Map<String, dynamic>.from(item);
      updatedData[field] = value;
      updatedData['tanggalUpdate'] = DateTime.now().toIso8601String().split('T')[0];
      // Pastikan semua field penting selalu ada
      updatedData['noPO'] = updatedData['noPO'] ?? '';
      updatedData['stockCode'] = updatedData['stockCode'] ?? '';
      updatedData['deskripsiMaterial'] = updatedData['deskripsiMaterial'] ?? '';
      updatedData['jumlahTersedia'] = updatedData['jumlahTersedia'] ?? '';
      updatedData['satuan'] = updatedData['satuan'] ?? '';
      updatedData['lokasiGudang'] = updatedData['lokasiGudang'] ?? '';
      updatedData['keterangan'] = updatedData['keterangan'] ?? '';
      await _persediaanService.updatePersediaan(id, updatedData);
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal menyimpan data: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  // Export data ke Excel (Web & Android)
  Future<void> _downloadExcel() async {
    try {
      // Get current data from stream
      final snapshot = await _persediaanService.getPersediaanStream().first;
      
      var excelFile = excel.Excel.createExcel();
      var sheet = excelFile['Sheet1'];

      // TITLE - PERSEDIAAN BARANG DATA
      sheet.appendRow(['PERSEDIAAN BARANG']);
      sheet.appendRow([]); // Spacing
      
      sheet.appendRow([
        'No',
        'No. PO',
        'Stock Code',
        'Deskripsi Material',
        'Jumlah Tersedia',
        'Satuan',
        'Lokasi Gudang',
        'Keterangan',
        'Tanggal Update',
        'Link Foto',
      ]);

      for (int i = 0; i < snapshot.length; i++) {
        final item = snapshot[i];
        if ((item['deskripsiMaterial']?.toString() ?? '').isNotEmpty ||
            (item['noPO']?.toString() ?? '').isNotEmpty ||
            (item['stockCode']?.toString() ?? '').isNotEmpty) {
          sheet.appendRow([
            i + 1,
            item['noPO'] ?? '',
            item['stockCode'] ?? '',
            item['deskripsiMaterial'] ?? '',
            item['jumlahTersedia']?.toString() ?? '',
            item['satuan'] ?? '',
            item['lokasiGudang'] ?? '',
            item['keterangan'] ?? '',
            item['tanggalUpdate'] ?? '',
            item['fotoUrl'] ?? '-',
          ]);
        }
      }

      final List<int>? rawBytes = excelFile.encode();
      if (rawBytes == null) {
        throw Exception('Excel file encoding failed');
      }

      final Uint8List fileBytes = Uint8List.fromList(rawBytes);
      final fileName = 'Persediaan_Barang_${DateTime.now().millisecondsSinceEpoch}.xlsx';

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
                    text: 'File Excel Persediaan Barang - MONIKIN',
                    subject: 'Persediaan Barang - MONIKIN',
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
      isEditing = !isEditing;
    });
  }

  // Widget text field custom
  Widget _buildTextField(
    String value,
    Function(String) onChanged, {
    bool enabled = true,
  }) {
    final isKaryawan = _currentUser != null && _currentUser!.role.toLowerCase() == 'karyawan';
    // Karyawan bisa edit jika mode editing aktif
    return isEditing && enabled
        ? TextFormField(
          initialValue: value,
          decoration: InputDecoration(
            border: InputBorder.none,
            hintText: 'Masukkan data...',
            hintStyle: TextStyle(color: Colors.grey.shade400),
            contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            isDense: true,
          ),
          onChanged: onChanged,
        )
        : Container(
          padding: EdgeInsets.all(8),
          child: Text(
            value.isNotEmpty ? value : '-',
            style: TextStyle(fontSize: 14),
          ),
        );
  }

  // Fungsi untuk memilih gambar
  Future<void> _pickFoto() async {
    final XFile? image = await _picker.pickImage(source: ImageSource.gallery);
    if (image != null) {
      final bytes = await image.readAsBytes();
      setState(() {
        _selectedFotoData = bytes;
        _selectedFotoUrl = null;
      });
    }
  }

  // Tambahkan fotoData ke data saat tambah/update
  Future<void> _addOrUpdatePersediaan(Map<String, dynamic> data, {String? id}) async {
    if (_selectedFotoData != null) {
      data['fotoData'] = _selectedFotoData;
    }
    if (id == null) {
      await _persediaanService.addPersediaan(data);
    } else {
      await _persediaanService.updatePersediaan(id, data);
    }
    setState(() {
      _selectedFotoData = null;
      _selectedFotoUrl = null;
    });
    await _initializeData();
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading || _currentUser == null) {
      return Scaffold(
        appBar: AppBar(title: Text('Loading...')),
        body: Center(child: CircularProgressIndicator()),
      );
    }
    // Karyawan bisa akses, tapi hanya read-only
    final isKaryawan = _currentUser!.role.toLowerCase() == 'karyawan';
    final isEditable = _currentUser!.isAdmin || _currentUser!.isSupervisor || _currentUser!.role.toLowerCase() == 'gudang';
    if (!(isEditable || isKaryawan)) {
      return Scaffold(
        appBar: AppBar(title: Text('Akses Ditolak')),
        body: Center(
          child: Text(
            'Hanya Admin, Supervisor, Gudang, dan Karyawan yang dapat mengakses halaman ini',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: Text(
          'Persediaan Barang',
          style: TextStyle(
            color: Colors.green.shade700,
            fontWeight: FontWeight.bold,
          ),
        ),
        iconTheme: IconThemeData(color: Colors.green.shade700),
        actions: [
          IconButton(
            icon: Icon(isEditing ? Icons.save : Icons.edit),
            onPressed: _toggleEditMode, // Semua role bisa toggle edit mode
            tooltip: isEditing ? 'Simpan' : 'Edit',
          ),
          Builder(
            builder: (context) => IconButton(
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
            // Action buttons
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                ElevatedButton.icon(
                  onPressed: isEditing ? _addRow : null, // Karyawan bisa tambah baris jika mode edit
                  icon: Icon(Icons.add),
                  label: Text('Tambah Baris'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isEditing ? Colors.green.shade700 : Colors.grey,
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
              child: StreamBuilder<List<Map<String, dynamic>>>(
                stream: _persediaanService.getPersediaanStream(),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(child: Text('Error: ${snapshot.error}'));
                  }
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return Center(child: CircularProgressIndicator());
                  }
                  final items = snapshot.data ?? [];
                  return SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.vertical,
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
                          DataColumn(label: Text('Tanggal Update')),
                          DataColumn(label: Text('Stock Code')),
                          DataColumn(label: Text('No. PO')),
                          DataColumn(label: Text('Deskripsi Material')),
                          DataColumn(label: Text('Jumlah')),
                          DataColumn(label: Text('Aksi')),
                        ],
                        rows: List.generate(items.length, (index) {
                          final row = items[index];
                          final id = row['id'] ?? '';
                          return DataRow(
                            cells: [
                              DataCell(Text('${index + 1}')),
                              DataCell(
                                _buildTextField(
                                  row['tanggalUpdate'] ?? '',
                                  (val) => _updateField(id, 'tanggalUpdate', val),
                                ),
                              ),
                              DataCell(
                                _buildTextField(
                                  row['stockCode'] ?? '',
                                  (val) => _updateField(id, 'stockCode', val),
                                ),
                              ),
                              DataCell(
                                _buildTextField(
                                  row['noPO'] ?? '',
                                  (val) => _updateField(id, 'noPO', val),
                                ),
                              ),
                              DataCell(
                                _buildTextField(
                                  row['deskripsiMaterial'] ?? '',
                                  (val) => _updateField(id, 'deskripsiMaterial', val),
                                ),
                              ),
                              DataCell(
                                _buildTextField(
                                  row['jumlahTersedia']?.toString() ?? '',
                                  (val) => _updateField(id, 'jumlahTersedia', val),
                                ),
                              ),
                              DataCell(
                                isEditing
                                    ? IconButton(
                                        icon: Icon(Icons.delete, color: Colors.red),
                                        onPressed: () => _deleteRow(id),
                                        tooltip: 'Hapus baris',
                                      )
                                    : SizedBox.shrink(),
                              ),
                            ],
                          );
                        }),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
} 
// Selesai, tinggal dipakai buat kelola stok persediaan 