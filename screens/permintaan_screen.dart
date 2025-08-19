// Halaman Permintaan Barang - Buat catat, kelola, dan upload permintaan barang ke gudang
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart'; // Buat simpan data lokal
import 'dart:convert';
import 'drawer.dart'; // Drawer navigasi
import '../widgets/scrollable_data_table.dart';
import 'dart:typed_data';
import 'file_saver.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:image_picker/image_picker.dart'; // Buat ambil foto
import '../services/auth_service.dart'; // Service auth
import '../services/permintaan_service.dart'; // Service permintaan
import '../models/user_model.dart'; // Model user
import 'package:excel/excel.dart' as excel; // Buat export Excel
import 'package:cloud_firestore/cloud_firestore.dart'; // Firestore
import 'package:firebase_storage/firebase_storage.dart'; // Storage foto
import 'package:flutter_image_compress/flutter_image_compress.dart'; // Kompres foto
import '../utils/web_download_helper.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import 'package:open_file/open_file.dart';

class PermintaanPage extends StatefulWidget {
  const PermintaanPage({super.key});

  @override
  _PermintaanPageState createState() => _PermintaanPageState();
}

class _PermintaanPageState extends State<PermintaanPage> {
  List<Map<String, dynamic>> items = []; // Data permintaan
  bool isEditing = false; // Mode edit
  final AuthService _authService = AuthService(); // Service auth
  final PermintaanService _permintaanService = PermintaanService(); // Service permintaan
  UserModel? _currentUser; // Data user login
  final ImagePicker _picker = ImagePicker(); // Buat ambil foto

  @override
  void initState() {
    super.initState();
    _initializeData(); // Ambil data awal
  }

  // Inisialisasi data user dan permintaan
  Future<void> _initializeData() async {
    try {
      _currentUser = await _authService.getCurrentUserData();
      await _loadSavedData();
    _addInitialRow();
    } catch (e) {
      print('Error initializing data: $e');
    }
  }

  // Tambah baris awal kalau data kosong
  void _addInitialRow() {
    if (items.isEmpty) {
      items.add({
        'no': 1,
        'wo': '',
        'jenisMaterial': '',
        'spesifikasi': '',
        'jumlah': '',
        'satuan': '',
        'equipmentArea': '',
        'picPengusul': '',
        'statusUsulan': '',
        'keterangan': '',
        'nomorPR': '',
        'nomorPO': '',
        'fotoSpesifikasi': false,
        'fotoData': null,
        'fotoUrl': '', // Tambahkan fotoUrl
        'docId': '',
      });
    }
  }

  // Biar nomor urut selalu benar
  void _reorderNumbers() {
    for (int i = 0; i < items.length; i++) {
      items[i]['no'] = i + 1;
    }
  }

  // Ambil data permintaan dari Firestore (atau local storage kalau gagal)
  Future<void> _loadSavedData() async {
    try {
      print('Loading permintaan data from Firestore...');
      
      // Get data from Firestore
      final firestoreData = await _permintaanService.getPermintaanStream().first;
      print('Firestore data count: ${firestoreData.length}');
      
      if (firestoreData.isNotEmpty) {
        print('Sample Firestore data: ${firestoreData.first}');
        
        // Convert Firestore data ke format yang dipakai UI
        final convertedData = firestoreData.where((doc) {
          // Filter dokumen kosong
          return (doc['wo']?.toString().isNotEmpty ?? false) ||
                 (doc['jenisMaterial']?.toString().isNotEmpty ?? false) ||
                 (doc['spesifikasi']?.toString().isNotEmpty ?? false);
        }).map((doc) {
          final fotoDataRaw = doc['fotoData'];
          Uint8List? fotoData;
          if (fotoDataRaw != null) {
            try {
              if (fotoDataRaw is Uint8List) {
                fotoData = fotoDataRaw;
              } else if (fotoDataRaw is List<int>) {
                fotoData = Uint8List.fromList(fotoDataRaw);
              } else if (fotoDataRaw is List<dynamic>) {
                fotoData = Uint8List.fromList(List<int>.from(fotoDataRaw));
              } else if (fotoDataRaw is String) {
                // Handle base64 encoded string
                final bytes = base64Decode(fotoDataRaw);
                fotoData = Uint8List.fromList(bytes);
              }
              print('Foto data converted successfully: ${fotoData?.length} bytes');
            } catch (e) {
              print('Error converting foto data: $e');
              fotoData = null;
            }
          }
          return {
            'no': doc['no'] ?? 1,
            'wo': doc['wo'] ?? '',
            'jenisMaterial': doc['jenisMaterial'] ?? '',
            'spesifikasi': doc['spesifikasi'] ?? '',
            'jumlah': doc['jumlah'] ?? '',
            'satuan': doc['satuan'] ?? '',
            'equipmentArea': doc['equipmentArea'] ?? '',
            'picPengusul': doc['picPengusul'] ?? '',
            'statusUsulan': doc['statusUsulan'] ?? '',
            'keterangan': doc['keterangan'] ?? '',
            'nomorPR': doc['nomorPR'] ?? '',
            'nomorPO': doc['nomorPO'] ?? '',
            'fotoSpesifikasi': doc['fotoSpesifikasi'] ?? false,
            'fotoData': fotoData,
            'fotoUrl': doc['fotoUrl'] ?? '', // <-- Tambahkan ini
            'docId': doc['docId'] ?? '',
          };
        }).toList();
        
        // Urutkan data biar rapi
        convertedData.sort((a, b) => (a['no'] ?? 0).compareTo(b['no'] ?? 0));
        
        print('Converted data count: ${convertedData.length}');
        print('First item data: ${convertedData.first}');
        
        // Debug: cek fotoUrl
        for (var item in convertedData) {
          print('Item ${item['wo']}: fotoUrl = "${item['fotoUrl']}"');
        }
        
        setState(() {
          items = convertedData;
          _reorderNumbers();
        });
        
        // Kalau kosong, tambah baris awal
        if (convertedData.isEmpty) {
          _addInitialRow();
        }
      } else {
        print('No data found in Firestore, using local data as fallback');
        // Fallback ke local data kalau Firestore kosong
        final prefs = await SharedPreferences.getInstance();
        final savedData = prefs.getString('permintaan_data');
        if (savedData != null) {
          final localData = List<Map<String, dynamic>>.from(json.decode(savedData));
          // Urutkan data lokal
          localData.sort((a, b) => (a['no'] ?? 0).compareTo(b['no'] ?? 0));
          setState(() {
            items = localData;
            _reorderNumbers();
          });
        } else {
          _addInitialRow();
        }
      }
    } catch (e) {
      print('Error loading data from Firestore: $e');
      // Fallback ke local data kalau error
      final prefs = await SharedPreferences.getInstance();
      final savedData = prefs.getString('permintaan_data');
      if (savedData != null) {
        final localData = List<Map<String, dynamic>>.from(json.decode(savedData));
        
        // Pastikan semua item memiliki field fotoUrl
        for (var item in localData) {
          if (!item.containsKey('fotoUrl')) {
            item['fotoUrl'] = '';
          }
        }
        
        // Urutkan data lokal
        localData.sort((a, b) => (a['no'] ?? 0).compareTo(b['no'] ?? 0));
        
        print('Local data loaded: ${localData.length} items');
        for (var item in localData) {
          print('Local item ${item['wo']}: fotoUrl = "${item['fotoUrl']}"');
        }
        
        setState(() {
          items = localData;
          _reorderNumbers();
        });
      } else {
        _addInitialRow();
      }
    }
  }

  // Simpan data permintaan ke local storage
  Future<void> _saveData() async {
    // Pastikan semua item memiliki field fotoUrl sebelum save
    for (var item in items) {
      if (!item.containsKey('fotoUrl')) {
        item['fotoUrl'] = '';
      }
    }
    
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('permintaan_data', json.encode(items));
    
    print('Data saved to local storage: ${items.length} items');
    for (var item in items) {
      print('Saved item ${item['wo']}: fotoUrl = "${item['fotoUrl']}"');
    }
  }

  // Fungsi konversi universal ke List<int>
  toIntList(dynamic data) {
    if (data == null) return null;
    if (data is Uint8List) return data.toList();
    if (data is List<int>) return data;
    if (data is List<dynamic>) return List<int>.from(data);
    try {
      return List<int>.from(data as Iterable);
    } catch (_) {
      return null;
    }
  }

  // Fungsi konversi universal ke Uint8List
  toUint8List(dynamic data) {
    if (data == null) return Uint8List(0);
    if (data is Uint8List) return data;
    if (data is List<int>) return Uint8List.fromList(data);
    if (data is List<dynamic>) return Uint8List.fromList(List<int>.from(data));
    return Uint8List(0);
  }

  // Kompres gambar sebelum upload
  Future<Uint8List> compressImage(Uint8List imageBytes) async {
    try {
      final compressed = await FlutterImageCompress.compressWithList(
        imageBytes,
        minWidth: 800,
        minHeight: 800,
        quality: 60,
        format: CompressFormat.jpeg,
      );
      return compressed;
    } catch (e) {
      print('Error compressing image: $e');
      return imageBytes;
    }
  }

  // Simpan satu permintaan ke Firestore
  Future<void> savePermintaanToFirestore(Map<String, dynamic> data) async {
    try {
      String? docId = data['docId'];
      final fotoData = data['fotoData'];
      print('Saving foto data: ${fotoData != null ? fotoData.length : 0} bytes');
      print('Saving fotoUrl: ${data['fotoUrl'] ?? 'Tidak ada'}');
      
      final dataToSave = {
        'no': data['no'],
        'wo': data['wo'],
        'jenisMaterial': data['jenisMaterial'],
        'spesifikasi': data['spesifikasi'],
        'jumlah': data['jumlah'],
        'satuan': data['satuan'],
        'equipmentArea': data['equipmentArea'],
        'picPengusul': data['picPengusul'],
        'statusUsulan': data['statusUsulan'],
        'keterangan': data['keterangan'],
        'nomorPR': data['nomorPR'],
        'nomorPO': data['nomorPO'],
        'fotoSpesifikasi': data['fotoSpesifikasi'],
        'fotoData': toIntList(fotoData),
        'fotoUrl': data['fotoUrl'] ?? '', // Tambahkan fotoUrl
      };
      
      if (docId == null || docId.isEmpty) {
        await _permintaanService.addPermintaan(dataToSave);
        print('Added new permintaan to Firestore');
      } else {
        await _permintaanService.updatePermintaan(docId, dataToSave);
        print('Updated permintaan in Firestore: $docId');
      }
    } catch (e) {
      print('Error saving to Firestore: $e');
      throw e;
    }
  }

  // Hapus permintaan dari Firestore
  Future<void> deletePermintaanFromFirestore(String? docId) async {
    if (docId == null || docId.isEmpty) return;
    try {
      await _permintaanService.deletePermintaan(docId);
      print('Deleted permintaan from Firestore: $docId');
    } catch (e) {
      print('Error deleting from Firestore: $e');
      throw e;
    }
  }

  // Simpan semua permintaan ke Firestore
  Future<void> saveAllPermintaanToFirestore() async {
    try {
      print('Saving all permintaan data to Firestore...');
      int savedCount = 0;
      _reorderNumbers();
      
      for (var item in items) {
        if ((item['wo']?.toString().isNotEmpty ?? false) ||
            (item['jenisMaterial']?.toString().isNotEmpty ?? false)) {
          await savePermintaanToFirestore(item);
          savedCount++;
        }
      }
      
      print('Successfully saved $savedCount items to Firestore');
      
      // Refresh data from Firestore to get updated docIds
      await _loadSavedData();
      
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Data berhasil disimpan ke Firestore'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      print('Error saving all data to Firestore: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error menyimpan data: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  // Tambah baris baru
  void _addRow() {
    setState(() {
      final newRow = {
        'no': items.length + 1,
        'wo': '',
        'jenisMaterial': '',
        'spesifikasi': '',
        'jumlah': '',
        'satuan': '',
        'equipmentArea': '',
        'picPengusul': '',
        'statusUsulan': '',
        'keterangan': '',
        'nomorPR': '',
        'nomorPO': '',
        'fotoSpesifikasi': false,
        'fotoData': null,
        'fotoUrl': '', // Tambahkan fotoUrl
        'docId': '',
      };
      items.add(newRow);
    });
    _saveData();
  }

  // Hapus baris
  void _deleteRow(int index) async {
    if (items.length > 1) {
      final docId = items[index]['docId'];
      await deletePermintaanFromFirestore(docId);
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
  void _updateField(int index, String field, String value) {
    setState(() {
      items[index][field] = value;
    });
    // savePermintaanToFirestore(items[index]); // Dihapus agar tidak auto-save

    // Auto add new row kalau ini baris terakhir dan sudah diisi
    if (index == items.length - 1 && value.isNotEmpty) {
      _addRow();
    }

    _saveData();
  }

  // Upload/ganti foto spesifikasi
  Future<void> _uploadFotoSpesifikasi(int index) async {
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

      if (source != null) {
        final XFile? image = await _picker.pickImage(source: source);
        if (image != null) {
          final bytes = await image.readAsBytes();
          final compressedBytes = await compressImage(bytes);
          print('Image uploaded: ${bytes.length} bytes, compressed: ${compressedBytes.length} bytes');
          setState(() {
            items[index]['fotoSpesifikasi'] = true;
            items[index]['fotoData'] = compressedBytes;
          });
          _saveData();
          
          // Auto save to Firestore if this item has a docId
          if (items[index]['docId'] != null && items[index]['docId'].isNotEmpty) {
            await savePermintaanToFirestore(items[index]);
            // Setelah update, ambil url terbaru dari Firestore dan update ke state
            final doc = await FirebaseFirestore.instance.collection('permintaan_barang').doc(items[index]['docId']).get();
            final data = doc.data();
            if (data != null && data['fotoUrl'] != null) {
              setState(() {
                items[index]['fotoUrl'] = data['fotoUrl'];
              });
            }
          }
        }
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error uploading foto: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  // Preview/ganti/hapus foto spesifikasi
  void _showFotoPreview(int index) {
    final fotoData = items[index]['fotoData'];
    if (fotoData != null) {
      print('Showing foto preview for index $index, data length: ${fotoData.length}');
      showDialog(
        context: context,
        builder: (BuildContext context) {
          return AlertDialog(
            title: Text('Foto Spesifikasi'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  constraints: BoxConstraints(
                    maxHeight: 500,
                    maxWidth: 500,
                  ),
                  child: Image.memory(
                    toUint8List(fotoData),
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) {
                      print('Error displaying image: $error');
                      return Container(
                        height: 300,
                        width: 300,
                        color: Colors.grey[300],
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.error, size: 50, color: Colors.red),
                            SizedBox(height: 10),
                            Text('Error loading image'),
                            Text('Data length: ${fotoData.length}'),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    ElevatedButton(
                      onPressed: () => _uploadFotoSpesifikasi(index),
                      child: Text('Ganti Foto'),
                    ),
                    ElevatedButton(
                      onPressed: () async {
                        setState(() {
                          items[index]['fotoSpesifikasi'] = false;
                          items[index]['fotoData'] = null;
                        });
                        _saveData();
                        
                        // Auto save to Firestore if this item has a docId
                        if (items[index]['docId'] != null && items[index]['docId'].isNotEmpty) {
                          await savePermintaanToFirestore(items[index]);
                        }
                        
                        Navigator.pop(context);
                      },
                      style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
                      child: Text('Hapus Foto'),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      );
    }
  }

  // Export data ke Excel (khusus web)
  Future<void> _downloadExcel() async {
    try {
      var excelFile = excel.Excel.createExcel();
      var sheet = excelFile['Sheet1'];

      // TITLE - PERMINTAAN BARANG DATA
      sheet.appendRow(['PERMINTAAN BARANG']);
      sheet.appendRow([]); // Spacing
      
      sheet.appendRow([
        'No',
        'WO',
        'Jenis Material',
        'Spesifikasi',
        'Jumlah',
        'Satuan',
        'Equipment/Area',
        'PIC Pengusul',
        'Status Usulan',
        'Keterangan',
        'Nomor PR/IR',
        'Nomor PO',
        'Ada Foto',
        'Link Foto',
      ]);

      // Debug: print semua data items
      print('=== DEBUG EXCEL DOWNLOAD ===');
      print('Total items: ${items.length}');
      
      for (var item in items) {
        print('Item: ${item['wo']} - FotoUrl: ${item['fotoUrl']} - FotoData: ${item['fotoData'] != null ? 'Ada' : 'Tidak Ada'}');
        
        if (item['wo'].toString().isNotEmpty ||
            item['jenisMaterial'].toString().isNotEmpty) {
          sheet.appendRow([
            item['no'],
            item['wo'],
            item['jenisMaterial'],
            item['spesifikasi'],
            item['jumlah'],
            item['satuan'],
            item['equipmentArea'],
            item['picPengusul'],
            item['statusUsulan'],
            item['keterangan'],
            item['nomorPR'],
            item['nomorPO'],
            item['fotoSpesifikasi'] == true && item['fotoData'] != null ? 'Ada Foto' : '-',
            item['fotoUrl'] ?? '-', // kolom link foto
          ]);
        }
      }
      
      // Debug: print summary
      int totalWithFoto = items.where((item) => 
        item['fotoUrl'] != null && 
        item['fotoUrl'].toString().isNotEmpty && 
        item['fotoUrl'] != '-'
      ).length;
      print('Total items dengan fotoUrl: $totalWithFoto');

      final List<int>? rawBytes = excelFile.encode();
      if (rawBytes == null) {
        throw Exception('Excel file encoding failed');
      }

      final Uint8List fileBytes = Uint8List.fromList(rawBytes);
      final fileName =
          'Permintaan_Barang_${DateTime.now().millisecondsSinceEpoch}.xlsx';

      if (kIsWeb) {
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
                    text: 'File Excel Permintaan Barang - MONIKIN',
                    subject: 'Permintaan Barang - MONIKIN',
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
  
  // Refresh data dari Firestore
  Future<void> _refreshData() async {
    try {
      await _loadSavedData();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Data berhasil diperbarui'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error memperbarui data: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  // Ganti mode edit/simpan
  void _toggleEditMode() async {
    // Role gudang tidak bisa edit
    if (_currentUser?.role.toLowerCase() == 'gudang') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Role Gudang hanya dapat melihat data'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }
    
    if (isEditing) {
      await saveAllPermintaanToFirestore();
      _saveData();
    }
    setState(() {
      isEditing = !isEditing;
    });
  }

  // Migrasi foto lama ke storage baru (khusus admin)
  Future<void> migrateFotoUrl() async {
    final firestore = FirebaseFirestore.instance;
    final storage = FirebaseStorage.instance;
    final collection = firestore.collection('permintaan_barang');
    final snapshot = await collection.get();
    int migrated = 0;
    for (final doc in snapshot.docs) {
      final data = doc.data();
      final fotoData = data['fotoData'];
      final fotoUrl = data['fotoUrl'];
      if (fotoData != null && (fotoUrl == null || (fotoUrl as String).isEmpty)) {
        try {
          final bytes = toUint8List(fotoData);
          final fileName = 'permintaan_migrasi_${doc.id}.jpg';
          final ref = storage.ref().child('permintaan_foto/$fileName');
          await ref.putData(bytes);
          final url = await ref.getDownloadURL();
          await doc.reference.update({'fotoUrl': url});
          migrated++;
        } catch (e) {
          print('Error migrating doc ${doc.id}: $e');
        }
      }
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Migrasi selesai! $migrated foto berhasil diupdate.')),
    );
    await _refreshData();
  }

  // Widget text field custom
  Widget _buildTextField(
    String value,
    Function(String) onChanged, {
    bool enabled = true,
    bool isStatusDropdown = false,
    bool isSpesifikasi = false,
    bool isKeterangan = false,
    int? rowIndex,
  }) {
    // Role gudang tidak bisa edit dropdown
    final isGudang = _currentUser?.role.toLowerCase() == 'gudang';
    
    if (isStatusDropdown && isEditing && enabled && !isGudang) {
      return DropdownButton<String>(
        value: value.isNotEmpty ? value : null,
        hint: Text('Pilih Status', style: TextStyle(fontSize: 12)),
        isExpanded: true,
        items: [
          DropdownMenuItem(value: 'Urgent', child: Text('Urgent')),
          DropdownMenuItem(value: 'Normal', child: Text('Normal')),
        ],
        onChanged: (val) => onChanged(val ?? ''),
      );
    }

    if (isSpesifikasi && isEditing && enabled && !isGudang) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Text input
          TextFormField(
            initialValue: value,
            decoration: InputDecoration(
              border: InputBorder.none,
              hintText: 'Tulis spesifikasi...',
              hintStyle: TextStyle(color: Colors.grey.shade400),
              contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              isDense: true,
            ),
            onChanged: onChanged,
            maxLines: 8,
            keyboardType: TextInputType.multiline,
          ),
          // Foto section
          Row(
            children: [
                             // Foto preview
               if (items[rowIndex!]['fotoSpesifikasi'] == true && items[rowIndex]['fotoData'] != null)
                 Container(
                   margin: EdgeInsets.only(top: 8, right: 8),
                   child: GestureDetector(
                     onTap: () => _showFotoPreview(rowIndex),
                                            child: Column(
                         children: [
                           Container(
                             decoration: BoxDecoration(
                               border: Border.all(color: Colors.grey.shade300),
                               borderRadius: BorderRadius.circular(4),
                             ),
                             child: ClipRRect(
                               borderRadius: BorderRadius.circular(4),
                               child: Image.memory(
                                 toUint8List(items[rowIndex]['fotoData']),
                                 fit: BoxFit.contain,
                                 errorBuilder: (context, error, stackTrace) {
                                   return Container(
                                     color: Colors.grey[300],
                                     child: Icon(Icons.error, color: Colors.red, size: 16),
                                   );
                                 },
                               ),
                             ),
                           ),
                           SizedBox(height: 4),
                           Text(
                             items[rowIndex]['fotoUrl'] != null && (items[rowIndex]['fotoUrl'] as String).isNotEmpty ? items[rowIndex]['fotoUrl'] : '-',
                             style: TextStyle(fontSize: 10, color: Colors.blue),
                             overflow: TextOverflow.ellipsis,
                             maxLines: 2,
                           ),
                         ],
                       ),
                   ),
                 ),
              // Upload button
              IconButton(
                icon: Icon(
                  items[rowIndex]['fotoSpesifikasi'] && items[rowIndex]['fotoData'] != null 
                    ? Icons.edit 
                    : Icons.camera_alt,
                  size: 16,
                  color: items[rowIndex]['fotoSpesifikasi'] && items[rowIndex]['fotoData'] != null 
                    ? Colors.blue 
                    : Colors.grey,
                ),
                onPressed: () {
                  if (items[rowIndex]['fotoSpesifikasi'] && items[rowIndex]['fotoData'] != null) {
                    _showFotoPreview(rowIndex);
                  } else {
                    _uploadFotoSpesifikasi(rowIndex);
                  }
                },
                tooltip: items[rowIndex]['fotoSpesifikasi'] && items[rowIndex]['fotoData'] != null 
                  ? 'Edit Foto' 
                  : 'Upload Foto',
              ),
              // Delete button
              if (items[rowIndex]['fotoSpesifikasi'] && items[rowIndex]['fotoData'] != null)
                IconButton(
                  icon: Icon(
                    Icons.delete,
                    size: 16,
                    color: Colors.red,
                  ),
                  onPressed: () async {
                    setState(() {
                      items[rowIndex]['fotoSpesifikasi'] = false;
                      items[rowIndex]['fotoData'] = null;
                    });
                    _saveData();
                    
                    // Auto save to Firestore if this item has a docId
                    if (items[rowIndex]['docId'] != null && items[rowIndex]['docId'].isNotEmpty) {
                      await savePermintaanToFirestore(items[rowIndex]);
                    }
                  },
                  tooltip: 'Hapus Foto',
                ),
            ],
          ),
        ],
      );
    }

    // Role gudang selalu read-only
    final canEdit = isEditing && enabled && !isGudang;
    
    return canEdit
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
          maxLines: isKeterangan ? 1 : 1,
        )
        : Container(
          padding: EdgeInsets.all(8),
          child: Tooltip(
            message: value.isNotEmpty ? value : '-',
            child: Text(
              value.isNotEmpty ? value : '-',
              style: TextStyle(fontSize: 14),
              softWrap: false,
              maxLines: isKeterangan ? 1 : 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: Text(
          'Permintaan Barang',
          style: TextStyle(
            color: Colors.green.shade700,
            fontWeight: FontWeight.bold,
          ),
        ),
        iconTheme: IconThemeData(color: Colors.green.shade700),
        actions: [
          // Edit button hanya untuk non-gudang
          if (_currentUser?.role.toLowerCase() != 'gudang')
            IconButton(
              icon: Icon(isEditing ? Icons.save : Icons.edit),
              onPressed: _toggleEditMode,
              tooltip: isEditing ? 'Simpan' : 'Edit',
            ),
          IconButton(
            icon: Icon(Icons.refresh),
            onPressed: _refreshData,
            tooltip: 'Refresh Data',
          ),
          // Migrasi button hanya untuk admin
          if (_currentUser?.isAdmin == true)
            IconButton(
              icon: Icon(Icons.cloud_upload),
              onPressed: migrateFotoUrl,
              tooltip: 'Migrasi FotoUrl Lama',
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
            // Pesan untuk role gudang
            if (_currentUser?.role.toLowerCase() == 'gudang')
              Container(
                width: double.infinity,
                padding: EdgeInsets.all(12),
                margin: EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.orange.shade100,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.orange.shade300),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, color: Colors.orange.shade700, size: 20),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Role Gudang: Anda hanya dapat melihat data permintaan barang',
                        style: TextStyle(
                          color: Colors.orange.shade800,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            
            // Tombol aksi
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Tombol Tambah Baris hanya untuk non-gudang
                if (_currentUser?.role.toLowerCase() != 'gudang')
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
                child: SingleChildScrollView(
                  scrollDirection: Axis.vertical,
                  child: DataTable(
                    headingRowColor: WidgetStateProperty.all(Colors.green.shade100),
                    headingTextStyle: TextStyle(
                      color: Colors.green.shade800,
                      fontWeight: FontWeight.bold,
                    ),
                    dataRowHeight: 300,
                    columnSpacing: 16,
                    columns: const [
                      DataColumn(label: Text('No.')),
                      DataColumn(label: Text('WO')),
                      DataColumn(label: Text('Jenis Material')),
                      DataColumn(label: Text('Spesifikasi')),
                      DataColumn(label: Text('Jumlah')),
                      DataColumn(label: Text('Satuan')),
                      DataColumn(label: Text('Equipment/Area')),
                      DataColumn(label: Text('PIC Pengusul')),
                      DataColumn(label: Text('Status Usulan')),
                      DataColumn(label: Text('Keterangan')),
                      DataColumn(label: Text('Nomor PR/IR')),
                      DataColumn(label: Text('Nomor PO')),
                      DataColumn(label: Text('Aksi')),
                    ],
                    rows: List.generate(items.length, (index) {
                      final row = items[index];
                      return DataRow(
                        cells: [
                          DataCell(Text('${row['no']}')),
                          DataCell(
                            _buildTextField(
                                row['wo'],
                                (val) => _updateField(index, 'wo', val),
                              ),
                            ),
                            DataCell(
                              _buildTextField(
                                row['jenisMaterial'],
                                (val) => _updateField(index, 'jenisMaterial', val),
                            ),
                          ),
                          DataCell(
                            isEditing
                              ? _buildTextField(
                                  row['spesifikasi'],
                                  (val) => _updateField(index, 'spesifikasi', val),
                                  isSpesifikasi: true,
                                  rowIndex: index,
                                )
                              : Container(
                                  width: 400, // Lebar kolom spesifikasi yang sangat lebar
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      // Text spesifikasi
                                      Expanded(
                                        child: Text(
                                          row['spesifikasi'] ?? '',
                                          style: TextStyle(fontSize: 14),
                                          softWrap: true,
                                          maxLines: null,
                                          overflow: TextOverflow.visible,
                                        ),
                                      ),
                                      // Foto spesifikasi
                                      if (row['fotoSpesifikasi'] == true && row['fotoData'] != null)
                                        Padding(
                                          padding: const EdgeInsets.only(left: 12.0),
                                          child: GestureDetector(
                                            onTap: () => _showFotoPreview(index),
                                            child: Column(
                                              children: [
                                                Container(
                                                  constraints: BoxConstraints(
                                                    maxWidth: 400,
                                                    maxHeight: 400,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    border: Border.all(color: Colors.grey.shade300),
                                                    borderRadius: BorderRadius.circular(4),
                                                  ),
                                                  child: ClipRRect(
                                                    borderRadius: BorderRadius.circular(4),
                                                    child: Image.memory(
                                                      toUint8List(row['fotoData']),
                                                      fit: BoxFit.contain,
                                                      errorBuilder: (context, error, stackTrace) {
                                                        return Container(
                                                          color: Colors.grey[300],
                                                          child: Icon(Icons.error, color: Colors.red),
                                                        );
                                                      },
                                                    ),
                                                  ),
                                                ),
                                                SizedBox(height: 4),
                                                Text(
                                                  row['fotoUrl'] != null && (row['fotoUrl'] as String).isNotEmpty ? row['fotoUrl'] : '-',
                                                  style: TextStyle(fontSize: 10, color: Colors.blue),
                                                  overflow: TextOverflow.ellipsis,
                                                  maxLines: 2,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                          ),
                          DataCell(
                            _buildTextField(
                              row['jumlah'],
                              (val) => _updateField(index, 'jumlah', val),
                            ),
                          ),
                          DataCell(
                            _buildTextField(
                                row['satuan'],
                                (val) => _updateField(index, 'satuan', val),
                              ),
                            ),
                            DataCell(
                              _buildTextField(
                                row['equipmentArea'],
                                (val) => _updateField(index, 'equipmentArea', val),
                              ),
                            ),
                            DataCell(
                              _buildTextField(
                                row['picPengusul'],
                                (val) => _updateField(index, 'picPengusul', val),
                            ),
                          ),
                          DataCell(
                            _buildTextField(
                                row['statusUsulan'],
                                (val) => _updateField(index, 'statusUsulan', val),
                                isStatusDropdown: true,
                              ),
                            ),
                                                      DataCell(
                            _buildTextField(
                              row['keterangan'],
                              (val) => _updateField(index, 'keterangan', val),
                              isKeterangan: true,
                            ),
                          ),
                          DataCell(
                            _buildTextField(
                                row['nomorPR'],
                                (val) => _updateField(index, 'nomorPR', val),
                              ),
                            ),
                            DataCell(
                              _buildTextField(
                                row['nomorPO'],
                                (val) => _updateField(index, 'nomorPO', val),
                            ),
                          ),
                          DataCell(
                            isEditing && items.length > 1 && _currentUser?.role.toLowerCase() != 'gudang'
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
            ),
          ],
        ),
      ),
    );
  }
}
// Selesai, tinggal dipakai buat catat permintaan barang
