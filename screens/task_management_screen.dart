import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:excel/excel.dart' as ex;
import 'package:image_picker/image_picker.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import 'package:open_file/open_file.dart';
import '../services/task_service.dart';
import '../services/auth_service.dart';
import '../services/status_utils.dart';
import '../models/user_model.dart';
import '../widgets/performance_charts.dart';
import '../widgets/modern_chart_card.dart';
import '../utils/web_download_helper.dart';
import 'drawer.dart';

class TaskManagementScreen extends StatefulWidget {
  const TaskManagementScreen({super.key});

  @override
  State<TaskManagementScreen> createState() => _TaskManagementScreenState();
}

class _TaskManagementScreenState extends State<TaskManagementScreen> with SingleTickerProviderStateMixin {
  final List<String> statusList = [
    'Pilih Status',
    'Inprogress',
    'Close',
    'Reschedule',
    'WMatt',
    'WShutt',
  ];
  final TaskService _taskService = TaskService();
  final AuthService _authService = AuthService();
  final ImagePicker _picker = ImagePicker();
  
  UserModel? _currentUser;
  String _selectedDate = '';
  Map<String, dynamic> _allTasks = {};
  Map<String, Map<String, dynamic>> _weeklyPerformance = {};
  Map<String, Map<String, dynamic>> _monthlyPerformance = {};
  Map<String, Map<String, dynamic>> _yearlyPerformance = {};
  Map<String, int> _dailyStatusCount = {}; // Status count untuk hari ini
  List<String> _availableDates = [];
  List<UserModel> _allPIC = [];
  Map<String, Map<String, dynamic>> _picDailyStats = {};
  
  bool _isLoading = false;
  bool _isLoadingPerformance = false;
  bool _isLoadingStatusCount = false;
  String _selectedFileName = 'Tidak ada file yang dipilih';

  TabController? _tabController;
  final List<String> _categories = ['Common', 'Boiler', 'Turbin'];
  String _selectedCategory = 'Common';

  // Tambahkan variabel untuk cache data
  Map<String, dynamic> _cachedTacticalData = {};
  Map<String, dynamic> _cachedNontacticalData = {};
  Map<String, dynamic> _cachedTechnicalData = {};
  Map<String, dynamic> _cachedNontechnicalData = {};
  String _cachedDate = '';

  // Fungsi utama untuk load semua data sekali saja
  Future<void> _loadAllDataForDate(String date) async {
    if (_cachedDate == date && _cachedTacticalData.isNotEmpty && _cachedNontacticalData.isNotEmpty) {
      // Data sudah ada di cache, langsung gunakan
      _processCachedData();
      return;
    }

    setState(() => _isLoading = true);
    
    try {
      // Ambil seluruh dokumen di tactical/nontactical collection
      final tacticalSnapshot = await FirebaseFirestore.instance.collection('tactical_work_order').get();
      final nontacticalSnapshot = await FirebaseFirestore.instance.collection('nontactical_work_order').get();

      // Proses hasil tactical
      final Map<String, dynamic> tacticalData = {};
      for (var doc in tacticalSnapshot.docs) {
        // Pastikan data WO valid (ada field 'wo' atau 'desc')
        final data = doc.data();
        if ((data['wo']?.toString().trim().isNotEmpty ?? false) || (data['desc']?.toString().trim().isNotEmpty ?? false)) {
          tacticalData[doc.id] = data;
        }
      }
      // Proses hasil nontactical
      final Map<String, dynamic> nontacticalData = {};
      for (var doc in nontacticalSnapshot.docs) {
        final data = doc.data();
        if ((data['wo']?.toString().trim().isNotEmpty ?? false) || (data['desc']?.toString().trim().isNotEmpty ?? false)) {
          nontacticalData[doc.id] = data;
        }
      }
      _cachedTacticalData = tacticalData;
      _cachedNontacticalData = nontacticalData;
      _cachedDate = date;

      // Proses semua data sekaligus
      _processCachedData();
      
    } catch (e) {
      print('Error loading all data: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error loading data: $e')),
      );
    } finally {
      setState(() => _isLoading = false);
    }
  }

  // Fungsi untuk memproses data yang sudah di-cache
  void _processCachedData() {
    // 1. Gabungkan semua task untuk tabel (hanya yang valid)
    Map<String, dynamic> combinedTasks = {};
    
    _cachedTacticalData.forEach((key, value) {
      if (value is Map<String, dynamic>) {
        // Hanya tambahkan jika ada content (wo, desc, atau pic)
        final hasContent = (value['wo']?.toString().trim().isNotEmpty ?? false) ||
                          (value['desc']?.toString().trim().isNotEmpty ?? false) ||
                          (value['pic']?.toString().trim().isNotEmpty ?? false);
        if (hasContent) {
          combinedTasks['tactical_$key'] = value;
        }
      }
    });
    
    _cachedNontacticalData.forEach((key, value) {
      if (value is Map<String, dynamic>) {
        // Hanya tambahkan jika ada content (wo, desc, atau pic)
        final hasContent = (value['wo']?.toString().trim().isNotEmpty ?? false) ||
                          (value['desc']?.toString().trim().isNotEmpty ?? false) ||
                          (value['pic']?.toString().trim().isNotEmpty ?? false);
        if (hasContent) {
          combinedTasks['nontactical_$key'] = value;
        }
      }
    });

    // 2. Hitung status count harian
    Map<String, int> statusCount = {
      'Close': 0,
      'WShutt': 0,
      'WMatt': 0,
      'Inprogress': 0,
      'Reschedule': 0,
      'Pilih Status': 0,
    };

    void processDataForStatus(Map<String, dynamic> data) {
      data.forEach((key, value) {
        if (value is Map<String, dynamic>) {
          final status = value['status']?.toString() ?? '';
          final hasContent = value['wo']?.toString().trim().isNotEmpty == true ||
                            value['desc']?.toString().trim().isNotEmpty == true ||
                            value['pic']?.toString().trim().isNotEmpty == true;
          
          if (hasContent) {
            // Debug: print status yang ditemukan
            print('Found status: "$status" for task: ${value['wo']}');
            
            // Normalisasi status untuk mapping yang benar
            String normalizedStatus = status.toLowerCase();
            String mappedStatus;
            if (normalizedStatus == 'inprogress' || normalizedStatus == 'in progress' || 
                normalizedStatus == 'in_progress' || status == 'InProgress' || status == 'Inprogress') {
              mappedStatus = 'Inprogress';
            } else if (normalizedStatus == 'close' || normalizedStatus == 'closed' || normalizedStatus == 'selesai') {
              mappedStatus = 'Close';
            } else if (normalizedStatus == 'wshutt' || normalizedStatus == 'w-shutt') {
              mappedStatus = 'WShutt';
            } else if (normalizedStatus == 'wmatt' || normalizedStatus == 'w-matt') {
              mappedStatus = 'WMatt';
            } else if (normalizedStatus == 'reschedule' || normalizedStatus == 'rescheduled') {
              mappedStatus = 'Reschedule';
            } else if (status.isEmpty || status == 'null' || status == 'undefined') {
              mappedStatus = 'Pilih Status';
            } else {
              // Status tidak dikenal, tampilkan apa adanya
              mappedStatus = 'Pilih Status';
            }
            // Tambahkan ke statusCount, jika belum ada, inisialisasi
            if (!statusCount.containsKey(mappedStatus)) {
              statusCount[mappedStatus] = 0;
            }
            statusCount[mappedStatus] = statusCount[mappedStatus]! + 1;
            print('Mapped "$status" to "$mappedStatus"');
          }
        }
      });
    }

    processDataForStatus(_cachedTacticalData);
    processDataForStatus(_cachedNontacticalData);

    // 3. Hitung statistik PIC harian
    Map<String, Map<String, dynamic>> picStats = {};
    
    for (final user in _allPIC) {
      int total = 0;
      int close = 0;
      final userNameNormalized = user.username.toString().replaceAll(' ', '').toLowerCase();
      void countUserTasks(Map<String, dynamic> data) {
        data.forEach((key, value) {
          if (value is Map<String, dynamic>) {
            final taskPIC = (value['pic']?.toString() ?? '').replaceAll(' ', '').toLowerCase();
            final taskStatus = (value['status']?.toString() ?? '').toLowerCase().replaceAll(' ', '');
            final hasContent = (value['wo']?.toString().trim().isNotEmpty ?? false) ||
                              (value['desc']?.toString().trim().isNotEmpty ?? false) ||
                              (value['pic']?.toString().trim().isNotEmpty ?? false);
            if (taskPIC == userNameNormalized && hasContent) {
              total++;
              // Mapping status close lebih fleksibel
              if (taskStatus == 'close' || taskStatus == 'closed' || taskStatus == 'selesai' || taskStatus == 'finish') {
                close++;
              }
            }
          }
        });
      }
      countUserTasks(_cachedTacticalData);
      countUserTasks(_cachedNontacticalData);
      double percent = total > 0 ? (close / total * 100) : 0;
      picStats[user.username] = {
        'total': total,
        'close': close,
        'percent': percent,
      };
    }

    print('Total tasks after filtering: ${combinedTasks.length}');
    print('Status count: $statusCount');

    // Update semua state sekaligus
    if (mounted) {
      setState(() {
        _allTasks = combinedTasks;
        _dailyStatusCount = statusCount;
        _picDailyStats = picStats;
      });
    }
  }

  // Tambahkan fungsi utilitas untuk membuat dokumen dummy jika collection kosong
  // Hapus fungsi _ensureCollectionsNotEmpty dan pemanggilannya di initState

  @override
  void initState() {
    super.initState();
    final today = DateTime.now();
    final todayStr = '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
    _selectedDate = todayStr;
    
    // Load semua data secara paralel dan efisien
    Future.wait([
      _loadAllDataForDate(todayStr),
      _loadAllPIC(),
      _authService.getCurrentUserData().then((user) {
        _currentUser = user;
        if (user != null) {
          _availableDates = _taskService.getAvailableDates(user.isAdmin);
        }
      }),
    ]).then((_) {
      // Setelah semua data loaded, load performance di background
      _loadPerformanceData();
    });
    
    _tabController = TabController(length: _categories.length, vsync: this);
    _tabController!.addListener(() {
      if (mounted) {
        setState(() {
          _selectedCategory = _categories[_tabController!.index];
        });
      }
    });
  }

  // Fungsi ini sudah tidak diperlukan karena sudah digabung ke initState
  // Future<void> _initializeData() async { ... }

  // Fungsi ini sudah tidak diperlukan karena sudah digabung ke _loadAllDataForDate
  // Future<void> _loadTasksForDate(String date) async { ... }

  // Fungsi ini sudah tidak diperlukan karena sudah digabung ke _loadAllDataForDate
  // Future<void> _loadDailyStatusCount() async { ... }

  Future<void> _loadPerformanceData() async {
    setState(() => _isLoadingPerformance = true);
    
    try {
      final weeklyData = await _taskService.getWeeklyPerformance();
      final monthlyData = await _taskService.getMonthlyPerformance();
      final yearlyData = await _taskService.getYearlyPerformance();
      
      setState(() {
        _weeklyPerformance = weeklyData;
        _monthlyPerformance = monthlyData;
        _yearlyPerformance = yearlyData;
      });
    } catch (e) {
      print('Error loading performance data: $e');
    } finally {
      setState(() => _isLoadingPerformance = false);
    }
  }

  Future<void> _pickExcelFile() async {
    if (!_currentUser!.isAdmin) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Hanya Admin yang dapat mengimport file Excel'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx', 'xls'],
        allowMultiple: false,
      );
      if (result != null && result.files.isNotEmpty) {
        final file = result.files.first;
        if (file.bytes != null) {
          await _readAndProcessExcelFile(file.bytes!);
          setState(() {
            _selectedFileName = file.name;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('File Excel berhasil dimuat: ${file.name}'),
              backgroundColor: Colors.green,
            ),
          );
        }
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal membaca file Excel: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  // Fungsi untuk menyimpan data Excel yang baru diupload
  Future<void> _saveExcelData(List<Map<String, dynamic>> excelData) async {
    try {
      print('💾 Menyimpan data Excel baru...');
      
      // Simpan data tactical
      for (var data in excelData.where((d) => d['jenis_wo'] == 'Tactical')) {
        await FirebaseFirestore.instance.collection('tactical_work_orders').add(data);
      }
      
      // Simpan data nontactical
      for (var data in excelData.where((d) => d['jenis_wo'] == 'Non Tactical')) {
        await FirebaseFirestore.instance.collection('nontactical_work_order').add(data);
      }
      
      print('✅ Data Excel berhasil disimpan');
    } catch (e) {
      print('❌ Error menyimpan data Excel: $e');
      throw e;
    }
  }

  Future<void> _readAndProcessExcelFile(Uint8List bytes) async {
    try {
      final excel = ex.Excel.decodeBytes(bytes);
      if (excel.tables.isEmpty) {
        throw Exception('File Excel kosong atau tidak valid');
      }
      final sheetName = excel.tables.keys.first;
      final sheet = excel.tables[sheetName];
      if (sheet == null || sheet.rows.isEmpty) {
        throw Exception('Sheet Excel kosong');
      }

      print('Reading Excel file with ${sheet.maxRows} rows');
      
      String currentCategory = '';
      int totalCount = 0;
      List<Map<String, dynamic>> excelData = []; // Kumpulkan data Excel terlebih dahulu
      for (int i = 0; i < sheet.maxRows; i++) {
        final row = sheet.rows[i];
        if (row.isEmpty) continue;
        // Gabungkan semua cell dalam satu baris untuk deteksi divisi
        String rowText = '';
        for (int j = 0; j < row.length && j < 10; j++) {
          final cellValue = row[j]?.value?.toString().trim() ?? '';
          if (cellValue.isNotEmpty) {
            rowText += '$cellValue ';
          }
        }
        rowText = rowText.trim().toUpperCase();
        // Deteksi header divisi
        if (rowText.contains('DIVISI COMMON')) {
          currentCategory = 'Common';
          print('Found DIVISI COMMON at row $i');
          continue;
        } else if (rowText.contains('DIVISI BOILER')) {
          currentCategory = 'Boiler';
          print('Found DIVISI BOILER at row $i');
          continue;
        } else if (rowText.contains('DIVISI TURBIN')) {
          currentCategory = 'Turbin';
          print('Found DIVISI TURBIN at row $i');
          continue;
        }
        // Skip jika belum ada kategori yang terdeteksi
        if (currentCategory.isEmpty) continue;
        // Skip header row dengan kolom NO, WORK ORDER, etc.
        if (rowText.contains('NO') && rowText.contains('WORK ORDER')) {
          print('Skipping header row at $i');
          continue;
        }
        // Skip baris kosong atau baris yang tidak memiliki data WO
        if (row.length < 2) continue;
        // Coba ambil data dari berbagai posisi kolom karena formatnya tidak konsisten
        String wo = '';
        String desc = '';
        String typeWO = '';
        String pic = '';
        String? status = null;
        // Cari Work Order (biasanya dimulai dengan WO)
        int woColumnIndex = -1;
        for (int j = 0; j < row.length && j < 8; j++) {
          final cellValue = row[j]?.value?.toString().trim() ?? '';
          if (cellValue.toUpperCase().startsWith('WO') && cellValue.length > 2) {
            woColumnIndex = j;
            wo = cellValue;
            break;
          }
        }
        if (wo.isEmpty) continue;
        // Ambil deskripsi (biasanya setelah WO)
        if (woColumnIndex >= 0 && woColumnIndex + 1 < row.length) {
          desc = row[woColumnIndex + 1]?.value?.toString().trim() ?? '';
        }
        // Cari Type WO (PM, CM, PAM)
        for (int j = 0; j < row.length; j++) {
          final cellValue = row[j]?.value?.toString().trim().toUpperCase() ?? '';
          if (cellValue == 'PM' || cellValue == 'CM' || cellValue == 'PAM') {
            typeWO = cellValue;
            // PIC biasanya setelah Type WO
            if (j + 1 < row.length) {
              pic = row[j + 1]?.value?.toString().trim() ?? '';
            }
            // Status biasanya setelah PIC
            if (j + 2 < row.length) {
              final statusValue = row[j + 2]?.value?.toString().trim() ?? '';
              if (statusValue.isNotEmpty) {
                switch (statusValue.toLowerCase()) {
                  case 'close': status = 'Close'; break;
                  case 'wshut':
                  case 'wshut mill':
                  case 'wshutt': status = 'WShutt'; break;
                  case 'wmatt': status = 'WMatt'; break;
                  case 'inprogress':
                  case 'in progress': status = 'Inprogress'; break;
                  case 'reschedule': status = 'Reschedule'; break;
                  default: status = null; // Status tidak dikenal atau kosong
                }
              } else {
                status = null; // Status kosong
              }
            }
            break;
          }
        }
        // Jika masih tidak ada PIC, cari nama yang bukan status
        if (pic.isEmpty) {
          for (int j = 0; j < row.length; j++) {
            final cellValue = row[j]?.value?.toString().trim() ?? '';
            if (cellValue.isNotEmpty &&
                !cellValue.toUpperCase().startsWith('WO') &&
                !['PM', 'CM', 'PAM', 'CLOSE', 'WSHUT', 'WSHUTT', 'WMATT', 'INPROGRESS', 'RESCHEDULE'].contains(cellValue.toUpperCase()) &&
                !RegExp(r'^\d+ 0$').hasMatch(cellValue) &&
                cellValue.length > 2) {
              pic = cellValue;
              break;
            }
          }
        }
        // Hanya proses jika ada Work Order dan Type WO valid
        if (wo.isNotEmpty && (typeWO == 'PM' || typeWO == 'CM')) {
          final nowIso = DateTime.now().toIso8601String();
          final taskData = {
            'wo': wo,
            'desc': desc.isNotEmpty ? desc : 'Deskripsi tidak tersedia',
            'typeWO': typeWO,
            'pic': pic.isNotEmpty ? pic : 'PIC tidak tersedia',
            'status': status,
            'category': currentCategory,
            'photo': false,
            'photoData': null,
            'assignedTo': pic.isNotEmpty ? pic : 'PIC tidak tersedia',
            'createdAt': nowIso,
            'jenis_wo': 'Tactical',
            'timestamp': nowIso,
          };
          excelData.add(taskData);
          totalCount++;
        } else if (wo.isNotEmpty && typeWO == 'PAM') {
          final nowIso = DateTime.now().toIso8601String();
          final taskData = {
            'wo': wo,
            'desc': desc.isNotEmpty ? desc : 'Deskripsi tidak tersedia',
            'typeWO': typeWO,
            'pic': pic.isNotEmpty ? pic : 'PIC tidak tersedia',
            'status': status,
            'category': currentCategory,
            'photo': false,
            'photoData': null,
            'assignedTo': pic.isNotEmpty ? pic : 'PIC tidak tersedia',
            'createdAt': nowIso,
            'jenis_wo': 'Non Tactical',
            'timestamp': nowIso,
          };
          excelData.add(taskData);
          totalCount++;
        }
      }
      
      // Konfirmasi sebelum menyimpan data Excel
      if (excelData.isNotEmpty) {
        final shouldSave = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('Konfirmasi Import'),
            content: Text('Ditemukan $totalCount data dari Excel. Data akan ditambahkan ke sistem. Lanjutkan?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text('Batal'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text('Simpan'),
              ),
            ],
          ),
        );
        
        if (shouldSave == true) {
          await _saveExcelData(excelData);
        } else {
          return; // User membatalkan
        }
      }
      
      // Reset cache dan reload data baru
      _cachedTacticalData.clear();
      _cachedNontacticalData.clear();
      _cachedDate = '';
      await _loadAllDataForDate(_selectedDate);
      _loadPerformanceData();
      
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Import selesai: $totalCount task berhasil diimport'),
          backgroundColor: Colors.blue,
        ),
      );
    } catch (e) {
      print('Error saat import Excel: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error processing Excel file: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _addNewTask() async {
    if (!_currentUser!.isAdmin) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Hanya Admin yang dapat menambahkan task'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (!_taskService.canEditTasksForDate(_selectedDate, _currentUser!.isAdmin)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Task hanya dapat ditambahkan pada tanggal hari ini'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (context) => _AddTaskDialog(),
    );

    if (result != null) {
      try {
        final taskData = {
          'wo': result['wo']!,
          'desc': result['desc']!,
          'typeWO': result['typeWO']!,
          'pic': result['pic']!,
          'status': null,
          'category': result['category']!,
          'photo': false,
          'photoData': null,
          'assignedTo': result['pic']!,
          'createdAt': DateTime.now().toIso8601String(),
        };

        // Otomatis pilah berdasarkan typeWO
        final typeWO = result['typeWO']!.toUpperCase();
        if (typeWO == 'CM' || typeWO == 'PM') {
          await _taskService.addTechnicalTask(_selectedDate, taskData);
        } else if (typeWO == 'PAM') {
          await _taskService.addNonTechnicalTask(_selectedDate, taskData);
        }
        
        // Reload data setelah tambah task
        await _loadAllDataForDate(_selectedDate);
        _loadPerformanceData(); // Load performance di background

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Task berhasil ditambahkan'),
            backgroundColor: Colors.green,
          ),
        );
      } catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error adding task: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _updateTaskStatus(String taskKey, String? newStatus) async {
    try {
      // Jika memilih "Pilih Status", set status menjadi null
      if (newStatus == 'Pilih Status') {
        newStatus = null;
      }
      
      // Cari task di technical atau non-technical
      final technicalTasks = await _taskService.getTechnicalTasksForDate(_selectedDate);
      final nonTechnicalTasks = await _taskService.getNonTechnicalTasksForDate(_selectedDate);
      
      bool isTechnical = technicalTasks.containsKey(taskKey);
      
      await _taskService.updateTaskStatus(
        _selectedDate, 
        taskKey, 
        newStatus, 
        _currentUser!.username,
        isTechnical
      );
      
      // Reload data setelah update status
      await _loadAllDataForDate(_selectedDate);
      _loadPerformanceData(); // Load performance di background

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Status task berhasil diupdate'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  // Fungsi untuk sync data dari Tactical WO
  Future<void> _syncFromTacticalWO() async {
    if (!_currentUser!.isAdmin) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Hanya Admin yang dapat sync data'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    try {
      setState(() => _isLoading = true);
      
      // Ambil SEMUA data dari Tactical WO
      final tacticalSnap = await FirebaseFirestore.instance
          .collection('tactical_work_order')
          .get();
      
      int syncCount = 0;

      // Proses setiap task dari Tactical WO
      for (final doc in tacticalSnap.docs) {
        final taskData = doc.data() as Map<String, dynamic>;
        
        // Skip jika task kosong
        if (taskData['wo']?.toString().trim().isEmpty == true) continue;
        
        // Buat data task untuk Task Management
        final newTaskData = {
          'wo': taskData['wo'] ?? '',
          'desc': taskData['desc'] ?? '',
          'typeWO': taskData['typeWO'] ?? 'PM', // Tactical WO biasanya PM/CM
          'pic': taskData['pic'] ?? '',
          'status': taskData['status'],
          'category': taskData['category'] ?? 'Common',
          'photo': taskData['photo'] ?? false,
          'photoData': taskData['photoData'],
          'assignedTo': taskData['pic'] ?? '',
          'createdAt': DateTime.now().toIso8601String(),
          'syncedFrom': 'tactical_wo',
        };

        // Tambah ke technical tasks (karena PM/CM)
        await _taskService.addTechnicalTask(_selectedDate, newTaskData);
        syncCount++;
      }

      // Reload data setelah sync
      await _loadAllDataForDate(_selectedDate);
      _loadPerformanceData();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Berhasil sync $syncCount task dari Tactical WO'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      print('Error syncing from Tactical WO: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error sync dari Tactical WO: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      setState(() => _isLoading = false);
    }
  }

  // Fungsi untuk sync data dari Non-Tactical WO
  Future<void> _syncFromNonTacticalWO() async {
    if (!_currentUser!.isAdmin) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Hanya Admin yang dapat sync data'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    try {
      setState(() => _isLoading = true);
      
      // Ambil SEMUA data dari Non-Tactical WO
      final nontacticalSnap = await FirebaseFirestore.instance
          .collection('nontactical_work_order')
          .get();
      
      int syncCount = 0;

      // Proses setiap task dari Non-Tactical WO
      for (final doc in nontacticalSnap.docs) {
        final taskData = doc.data() as Map<String, dynamic>;
        
        // Skip jika task kosong
        if (taskData['wo']?.toString().trim().isEmpty == true &&
            taskData['desc']?.toString().trim().isEmpty == true) continue;
        
        // Buat data task untuk Task Management
        final newTaskData = {
          'wo': taskData['wo'] ?? '',
          'desc': taskData['desc'] ?? '',
          'typeWO': taskData['typeWO'] ?? 'PAM', // Non-Tactical WO biasanya PAM
          'pic': taskData['pic'] ?? '',
          'status': taskData['status'],
          'category': taskData['category'] ?? 'Common',
          'photo': taskData['photo'] ?? false,
          'photoData': taskData['photoData'],
          'assignedTo': taskData['pic'] ?? '',
          'createdAt': DateTime.now().toIso8601String(),
          'syncedFrom': 'nontactical_wo',
        };

        // Tambah ke non-technical tasks (karena PAM)
        await _taskService.addNonTechnicalTask(_selectedDate, newTaskData);
        syncCount++;
      }

      // Reload data setelah sync
      await _loadAllDataForDate(_selectedDate);
      _loadPerformanceData();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Berhasil sync $syncCount task dari Non-Tactical WO'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      print('Error syncing from Non-Tactical WO: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error sync dari Non-Tactical WO: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      setState(() => _isLoading = false);
    }
  }

  void _showPhotoPreview(String taskKey) {
    // Cari task di technical atau non-technical
    final task = _allTasks[taskKey];
    if (task == null || task['photoData'] == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Tidak ada foto untuk ditampilkan')),
      );
      return;
    }

    // Handle different photo data formats
    Widget photoWidget;
    try {
      if (task['photoData'] is String) {
        // Jika data foto dalam format base64 string
        photoWidget = Image.memory(
          base64Decode(task['photoData']),
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) {
            return Container(
              color: Colors.grey.shade200,
              child: Icon(
                Icons.broken_image,
                color: Colors.grey.shade400,
                size: 64,
              ),
            );
          },
        );
      } else if (task['photoData'] is Uint8List) {
        // Jika data foto dalam format bytes
        photoWidget = Image.memory(
          task['photoData'],
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) {
            return Container(
              color: Colors.grey.shade200,
              child: Icon(
                Icons.broken_image,
                color: Colors.grey.shade400,
                size: 64,
              ),
            );
          },
        );
      } else {
        throw Exception('Format foto tidak didukung');
      }
    } catch (e) {
      photoWidget = Container(
        color: Colors.grey.shade200,
        child: Icon(
          Icons.broken_image,
          color: Colors.grey.shade400,
          size: 64,
        ),
      );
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
                  'Foto Task: ${task['wo']}',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                SizedBox(height: 8),
                Text(
                  'PIC: ${task['pic']}',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
                SizedBox(height: 16),
                Container(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(context).size.height * 0.6,
                    maxWidth: MediaQuery.of(context).size.width * 0.8,
                  ),
                  child: photoWidget,
                ),
                SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text('Tutup'),
                    ),
                    ElevatedButton(
                      onPressed: () {
                        Navigator.pop(context);
                        _uploadPhoto(taskKey);
                      },
                      child: Text('Ganti Foto'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _uploadPhoto(String taskKey) async {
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

        // Cari task di technical atau non-technical
        final technicalTasks = await _taskService.getTechnicalTasksForDate(_selectedDate);
        final nonTechnicalTasks = await _taskService.getNonTechnicalTasksForDate(_selectedDate);
        
        bool isTechnical = technicalTasks.containsKey(taskKey);
        
        await _taskService.updateTaskPhoto(
          _selectedDate,
          taskKey,
          base64Image,
          _currentUser!.username,
          isTechnical
        );

        // Reload data setelah upload foto
        await _loadAllDataForDate(_selectedDate);

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Foto berhasil diupload!'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal upload foto: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _loadAllPIC() async {
    final users = await _authService.getAllUsers();
    setState(() {
      _allPIC = users.where((u) => !u.isAdmin && !u.isSupervisor).toList();
    });
  }

  // Fungsi ini sudah tidak diperlukan karena sudah digabung ke _loadAllDataForDate
  // Future<void> _loadPICDailyStats() async { ... }

  // Fungsi untuk membuat thumbnail foto
  Widget _buildPhotoThumbnail(dynamic photoData) {
    try {
      if (photoData is String) {
        // Jika data foto dalam format base64 string
        return Image.memory(
          base64Decode(photoData),
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) {
            return Container(
              color: Colors.grey.shade200,
              child: Icon(
                Icons.broken_image,
                color: Colors.grey.shade400,
                size: 20,
              ),
            );
          },
        );
      } else if (photoData is Uint8List) {
        // Jika data foto dalam format bytes
        return Image.memory(
          photoData,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) {
            return Container(
              color: Colors.grey.shade200,
              child: Icon(
                Icons.broken_image,
                color: Colors.grey.shade400,
                size: 20,
              ),
            );
          },
        );
      } else {
        throw Exception('Format foto tidak didukung');
      }
    } catch (e) {
      return Container(
        color: Colors.grey.shade200,
        child: Icon(
          Icons.broken_image,
          color: Colors.grey.shade400,
          size: 20,
        ),
      );
    }
  }

  // Fungsi utilitas untuk sorting task berdasarkan kategori dan type WO
  int _compareTasks(Map<String, dynamic> a, Map<String, dynamic> b) {
    final categoryA = (a['category'] ?? '').toString();
    final categoryB = (b['category'] ?? '').toString();
    final typeA = (a['typeWO'] ?? a['jenis_wo'] ?? '').toString().toUpperCase();
    final typeB = (b['typeWO'] ?? b['jenis_wo'] ?? '').toString().toUpperCase();

    // Definisikan urutan kategori
    final categoryOrder = {
      'Common': 1,
      'Boiler': 2,
      'Turbin': 3,
    };

    // Definisikan urutan type WO
    final typeOrder = {
      'PM': 1,
      'CM': 2,
      'PAM': 3,
    };

    // Bandingkan kategori terlebih dahulu
    final categoryOrderA = categoryOrder[categoryA] ?? 999;
    final categoryOrderB = categoryOrder[categoryB] ?? 999;
    
    if (categoryOrderA != categoryOrderB) {
      return categoryOrderA.compareTo(categoryOrderB);
    }

    // Jika kategori sama, bandingkan type WO
    final typeOrderA = typeOrder[typeA] ?? 999;
    final typeOrderB = typeOrder[typeB] ?? 999;
    
    return typeOrderA.compareTo(typeOrderB);
  }

  List<Map<String, dynamic>> _getFilteredTasks() {
    final tasksList = _allTasks.entries.map((e) => e.value as Map<String, dynamic>).toList();
    final filteredTasks = tasksList.where((task) {
      final cat = (task['category'] ?? '').toString().toLowerCase();
      return cat == _selectedCategory.toLowerCase();
    }).toList();

    // Urutkan task berdasarkan kategori dan type WO
    // Urutan: Common PM, Common CM, Boiler PM, Boiler CM, Turbin PM, Turbin CM
    filteredTasks.sort(_compareTasks);

    return filteredTasks;
  }

  Widget _buildCombinedTasksTable() {
    final filteredTasks = _getFilteredTasks();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columns: [
          DataColumn(label: Text('WO')),
          DataColumn(label: Text('Deskripsi')),
          DataColumn(label: Text('Type')),
          DataColumn(label: Text('PIC')),
          DataColumn(label: Text('Category')),
          DataColumn(label: Text('Status')),
        ],
        rows: filteredTasks.isEmpty
            ? [
                DataRow(
                  cells: [
                    DataCell(Text('-')),
                    DataCell(Text('-')),
                    DataCell(Text('-')),
                    DataCell(Text('-')),
                    DataCell(Text('-')),
                    DataCell(Text('-')),
                  ],
                ),
              ]
            : filteredTasks.map((task) {
                return DataRow(
                  cells: [
                    DataCell(Text(task['wo'] ?? '')),
                    DataCell(Container(width: 200, child: Text(task['desc'] ?? '', overflow: TextOverflow.ellipsis, maxLines: 2))),
                    DataCell(Text(task['typeWO'] ?? task['jenis_wo'] ?? '')),
                    DataCell(Text(task['pic'] ?? '')),
                    DataCell(Text(task['category'] ?? '')),
                    DataCell(Text(task['status'] ?? '')),
                  ],
                );
              }).toList(),
      ),
    );
  }

  Widget _buildPICBarChart() {
    if (_allPIC.isEmpty) return SizedBox.shrink();
    final barData = _allPIC.map((pic) {
      final stat = _picDailyStats[pic.username] ?? {'total': 0, 'close': 0, 'percent': 0.0};
      return {
        'label': pic.username,
        'value': stat['percent'] ?? 0.0,
        'tooltip': '${stat['close']}/${stat['total']} close (${stat['percent'].toStringAsFixed(0)}%)',
      };
    }).toList();
    return Container(
      height: barData.length * 40.0 + 32,
      padding: EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: barData.map((bar) {
          final percent = (bar['value'] as double).clamp(0, 100);
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                SizedBox(
                  width: 80,
                  child: Text(bar['label'], style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                ),
                Tooltip(
                  message: bar['tooltip'],
                  child: Container(
                    height: 20,
                    width: percent * 2,
                    decoration: BoxDecoration(
                      color: Colors.blue,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
                SizedBox(width: 8),
                Text('${percent.toStringAsFixed(0)}%', style: TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }



  @override
  Widget build(BuildContext context) {
    if (_currentUser == null) {
      return Scaffold(
        body: Center(child: Text('Memuat data user...')),
      );
    }

    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: Text(
          'Task Management -  ${_currentUser!.role.toUpperCase()}',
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
      body: _isLoading
          ? SizedBox.shrink() // Hilangkan spinner loading dan teks
          : SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Date Selection and Controls
                  Container(
                    color: Colors.white,
                    padding: EdgeInsets.all(16),
                    child: Column(
                      children: [
                        _buildDateSelector(),
                        
                        if (_currentUser!.isAdmin) ...[
                          SizedBox(height: 16),
                          _buildAdminControls(),
                        ],
                      ],
                    ),
                  ),
                  
                  // Tasks Table
                  Container(
                    color: Colors.white,
                    margin: EdgeInsets.only(top: 8),
                    padding: EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Daftar Task (PM/CM/PAM)',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: Colors.grey.shade800,
                              ),
                            ),
                            IconButton(
                              onPressed: _isLoading ? null : () {
                                _loadAllDataForDate(_selectedDate);
                              },
                              icon: _isLoading 
                                ? SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : Icon(Icons.refresh, size: 20),
                              tooltip: 'Refresh data task',
                            ),
                          ],
                        ),
                        SizedBox(height: 16),
                        _buildTasksTable(),
                      ],
                    ),
                  ),
                  
                  // Daily Status Chart (Admin only)
                  if (_currentUser!.isAdmin)
                    Container(
                      color: Colors.white,
                      margin: EdgeInsets.only(top: 8),
                      padding: EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Pekerjaan Harian (PM/CM/PAM)',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Colors.grey.shade800,
                            ),
                          ),
                          SizedBox(height: 8),
                          _buildPICBarChart(),
                          SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  'Distribusi status semua task hari ini dari Excel yang diupload',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey.shade600,
                                  ),
                                ),
                              ),
                              IconButton(
                                onPressed: _isLoading ? null : () {
                                  _loadAllDataForDate(_selectedDate);
                                },
                                icon: _isLoading 
                                  ? SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : Icon(Icons.refresh, size: 20),
                                tooltip: 'Refresh diagram',
                              ),
                            ],
                          ),
                          SizedBox(height: 16),
                          Container(
                            height: 400,
                            child: _isLoading
                                ? Center(
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        CircularProgressIndicator(),
                                        SizedBox(height: 16),
                                        Text(
                                          'Memuat data status...',
                                          style: TextStyle(
                                            color: Colors.grey.shade600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : _dailyStatusCount.values.fold(0, (sum, count) => sum + count) > 0
                                    ? ModernPieChart(
                                        data: _dailyStatusCount,
                                        colors: {
                                          'Close': Colors.green,
                                          'WShutt': Colors.orange,
                                          'WMatt': Colors.yellow.shade700,
                                          'Inprogress': Colors.blue,
                                          'Reschedule': Colors.red,
                                          'Pilih Status': Colors.grey.shade500,
                                        },
                                      )
                                    : Center(
                                        child: Column(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Icon(
                                              Icons.pie_chart,
                                              size: 64,
                                              color: Colors.grey.shade400,
                                            ),
                                            SizedBox(height: 16),
                                            Text(
                                              'Belum ada data status hari ini',
                                              style: TextStyle(
                                                fontSize: 16,
                                                color: Colors.grey.shade600,
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                            SizedBox(height: 8),
                                            Text(
                                              'Upload Excel atau tambah task untuk melihat diagram',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: Colors.grey.shade500,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                          ),
                        ],
                      ),
                    ),
                    
                    // Performance Charts Section (Admin only)
                    if (_currentUser!.isAdmin && !_isLoadingPerformance)
                      Container(
                        color: Colors.white,
                        margin: EdgeInsets.only(top: 8),
                        padding: EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Kinerja Karyawan (Mingguan/Bulanan/Tahunan)',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: Colors.grey.shade800,
                              ),
                            ),
                            SizedBox(height: 8),
                            Text(
                              'Statistik kinerja karyawan berdasarkan task yang diselesaikan',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey.shade600,
                              ),
                            ),
                            SizedBox(height: 16),
                            Container(
                              height: 800,
                              child: PerformanceCharts(
                                weeklyPerformance: _weeklyPerformance,
                                monthlyPerformance: _monthlyPerformance,
                                yearlyPerformance: _yearlyPerformance,
                              ),
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            ),
    );
  }

  Widget _buildDateSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Pilih Tanggal',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 16,
            color: Colors.grey.shade800,
          ),
        ),
        SizedBox(height: 12),
        DropdownButtonFormField<String>(
          value: _selectedDate,
          decoration: InputDecoration(
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          ),
          items: _availableDates.map((date) {
            final dateTime = DateTime.parse(date);
            final isToday = date == DateTime.now().toIso8601String().split('T')[0];
            final canEdit = _taskService.canEditTasksForDate(date, _currentUser!.isAdmin);
            
            return DropdownMenuItem(
              value: date,
              child: Row(
                children: [
                  Text(
                    '${dateTime.day}/${dateTime.month}/${dateTime.year}',
                    style: TextStyle(
                      fontWeight: isToday ? FontWeight.bold : FontWeight.normal,
                      color: isToday ? Colors.blue : Colors.black,
                    ),
                  ),
                  if (isToday) ...[
                    SizedBox(width: 8),
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.blue,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        'Hari Ini',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                        ),
                      ),
                    ),
                  ],
                  if (canEdit && !isToday) ...[
                    SizedBox(width: 8),
                    Icon(Icons.edit, size: 16, color: Colors.green),
                  ],
                ],
              ),
            );
          }).toList(),
          onChanged: (value) {
            if (value != null) {
              setState(() {
                _selectedDate = value;
              });
              // Load data untuk tanggal baru
              _loadAllDataForDate(value);
              // _loadDailyStatusCount(); // Removed as _loadAllDataForDate handles this
              // _loadPICDailyStats(); // Removed as _loadAllDataForDate handles this
            }
          },
        ),
      ],
    );
  }

  Widget _buildAdminControls() {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _pickExcelFile,
                icon: Icon(Icons.file_upload),
                label: Text('Import Excel'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue.shade700,
                  foregroundColor: Colors.white,
                  padding: EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
            SizedBox(width: 12),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _downloadExcel,
                icon: Icon(Icons.download),
                label: Text('Export Excel'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green.shade700,
                  foregroundColor: Colors.white,
                  padding: EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _syncFromTacticalWO,
                icon: Icon(Icons.sync),
                label: Text('Sync dari Tactical WO'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange.shade700,
                  foregroundColor: Colors.white,
                  padding: EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
            SizedBox(width: 12),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _syncFromNonTacticalWO,
                icon: Icon(Icons.sync),
                label: Text('Sync dari Non-Tactical WO'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.purple.shade700,
                  foregroundColor: Colors.white,
                  padding: EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
          ],
        ),
        // Tombol migrasi sudah dihapus
      ],
    );
  }

  Widget _buildTasksTable() {
    if (_allTasks.isEmpty) {
      return Container(
        height: 200,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.task_alt,
                size: 64,
                color: Colors.grey.shade400,
              ),
              SizedBox(height: 16),
              Text(
                'Tidak ada task untuk tanggal ini',
                style: TextStyle(
                  fontSize: 16,
                  color: Colors.grey.shade600,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final canEdit = _taskService.canEditTasksForDate(_selectedDate, _currentUser!.isAdmin);
    // Filter hanya task yang valid (tidak kosong)
    final tasksList = _allTasks.entries.where((entry) {
      final task = entry.value as Map<String, dynamic>;
      return (task['wo']?.toString().trim().isNotEmpty ?? false) ||
             (task['desc']?.toString().trim().isNotEmpty ?? false) ||
             (task['pic']?.toString().trim().isNotEmpty ?? false);
    }).toList();

    // Urutkan task berdasarkan kategori dan type WO
    // Urutan: Common PM, Common CM, Boiler PM, Boiler CM, Turbin PM, Turbin CM
    tasksList.sort((a, b) {
      final taskA = a.value as Map<String, dynamic>;
      final taskB = b.value as Map<String, dynamic>;
      return _compareTasks(taskA, taskB);
    });

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columns: [
          DataColumn(label: Text('WO')),
          DataColumn(label: Text('Deskripsi')),
          DataColumn(label: Text('Type')),
          DataColumn(label: Text('PIC')),
          DataColumn(label: Text('Category')),
          DataColumn(label: Text('Status')),
          DataColumn(label: Text('Foto')),
          if (canEdit && !_currentUser!.isAdmin)
            DataColumn(label: Text('Update Status')),
        ],
        rows: tasksList.map((entry) {
          final taskKey = entry.key;
          final task = entry.value as Map<String, dynamic>;
          final isMyTask = task['pic']?.toString().toLowerCase() == _currentUser!.username.toLowerCase();

          return DataRow(
            cells: [
              DataCell(Text(task['wo'] ?? '')),
              DataCell(
                Container(
                  width: 200,
                  child: Text(
                    task['desc'] ?? '',
                    overflow: TextOverflow.ellipsis,
                    maxLines: 2,
                  ),
                ),
              ),
              DataCell(
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: _getTypeColor(task['typeWO']).withOpacity(0.1),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    task['typeWO'] ?? '',
                    style: TextStyle(
                      color: _getTypeColor(task['typeWO']),
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
              DataCell(Text(task['pic'] ?? '')),
              DataCell(Text(task['category'] ?? '')),
              DataCell(
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: _getStatusColor(task['status']).withOpacity(0.1),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    task['status'] ?? 'Pilih Status',
                    style: TextStyle(
                      color: _getStatusColor(task['status']),
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
              DataCell(
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Thumbnail foto atau icon status
                    if (task['photo'] == true && task['photoData'] != null) ...[
                      // Tampilkan thumbnail foto kecil
                      GestureDetector(
                        onTap: () => _showPhotoPreview(taskKey),
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.grey.shade300),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: _buildPhotoThumbnail(task['photoData']),
                          ),
                        ),
                      ),
                    ] else ...[
                      // Tampilkan icon status jika tidak ada foto
                      Icon(
                        task['photo'] == true ? Icons.check_circle : Icons.cancel,
                        color: task['photo'] == true ? Colors.green : Colors.red,
                        size: 20,
                      ),
                    ],
                    if (canEdit && isMyTask && !_currentUser!.isAdmin) ...[
                      SizedBox(width: 4),
                      // Tombol upload foto
                      IconButton(
                        icon: Icon(
                          task['photo'] == true ? Icons.edit : Icons.camera_alt,
                          size: 16,
                          color: task['photo'] == true ? Colors.blue : Colors.grey,
                        ),
                        onPressed: task['photo'] == true 
                          ? () => _showPhotoPreview(taskKey)  // Jika ada foto, tampilkan preview untuk ganti
                          : () => _uploadPhoto(taskKey),      // Jika tidak ada foto, upload
                        tooltip: task['photo'] == true ? 'Lihat/Ganti Foto' : 'Upload Foto',
                      ),
                    ],
                  ],
                ),
              ),
              if (canEdit && !_currentUser!.isAdmin)
                DataCell(
                  DropdownButton<String>(
                    value: StatusUtils.getValidStatuses().contains(normalizeStatus(task['status'])) ? normalizeStatus(task['status']) : 'Pilih Status',
                    items: StatusUtils.getValidStatuses().map((status) => DropdownMenuItem(value: status, child: Text(status))).toList(),
                    onChanged: (newStatus) {
                      _updateTaskStatus(taskKey, newStatus);
                    },
                  ),
                ),
            ],
          );
        }).toList(),
      ),
    );
  }

  Color _getTypeColor(String? typeWO) {
    switch (typeWO?.toUpperCase()) {
      case 'PM':
        return Colors.blue;
      case 'CM':
        return Colors.orange;
      case 'PAM':
        return Colors.purple;
      default:
        return Colors.grey;
    }
  }

  Color _getStatusColor(String? status) {
    switch (status) {
      case 'Close':
        return Colors.green;
      case 'Inprogress':
        return Colors.orange;
      case 'Reschedule':
        return Colors.red;
      case 'WMatt':
        return Colors.amber.shade700;
      case 'WShutt':
        return Colors.blue;
      default:
        return Colors.grey;
    }
  }

  // Fungsi untuk download Excel Task Management
  Future<void> _downloadExcel() async {
    try {
      var excelFile = ex.Excel.createExcel();
      
      // Sheet utama untuk semua data
      var mainSheet = excelFile['Sheet1'];
      
      // TITLE - TASK MANAGEMENT DATA
      mainSheet.appendRow(['TASK MANAGEMENT DATA']);
      mainSheet.appendRow([]); // Spacing
      
      // 1. DIAGRAM HARIAN - STATUS COUNT SUMMARY
      mainSheet.appendRow([]); // Spacing
      mainSheet.appendRow(['DIAGRAM HARIAN - STATUS COUNT SUMMARY']);
      mainSheet.appendRow(['Tanggal', _selectedDate]);
      mainSheet.appendRow([]); // Spacing
      
      // Header untuk diagram
      mainSheet.appendRow(['Status', 'Jumlah']);
      
      // Data diagram harian - hitung ulang dari data asli
      Map<String, int> excelStatusCount = {
        'Close': 0,
        'WShutt': 0,
        'WMatt': 0,
        'Inprogress': 0,
        'Reschedule': 0,
      };
      
      // Hitung dari tactical data
      for (var entry in _cachedTacticalData.entries) {
        final task = entry.value;
        if (task['wo']?.toString().isNotEmpty ?? false) {
          String status = task['status']?.toString() ?? '';
          if (excelStatusCount.containsKey(status)) {
            excelStatusCount[status] = excelStatusCount[status]! + 1;
          }
        }
      }
      
      // Hitung dari nontactical data
      for (var entry in _cachedNontacticalData.entries) {
        final task = entry.value;
        if (task['wo']?.toString().isNotEmpty ?? false) {
          String status = task['status']?.toString() ?? '';
          if (excelStatusCount.containsKey(status)) {
            excelStatusCount[status] = excelStatusCount[status]! + 1;
          }
        }
      }
      
      // Tampilkan status count yang sudah dihitung
      int totalTasks = 0;
      for (var entry in excelStatusCount.entries) {
        mainSheet.appendRow([entry.key, entry.value]);
        totalTasks += entry.value;
      }
      
      // Total row
      mainSheet.appendRow(['TOTAL', totalTasks]);
      mainSheet.appendRow([]); // Spacing
      
      // Visual representation untuk diagram (ASCII art)
      mainSheet.appendRow(['VISUAL REPRESENTATION:']);
      mainSheet.appendRow(['Status', 'Count', 'Bar Chart']);
      for (var entry in excelStatusCount.entries) {
        String barChart = '█' * entry.value; // Unicode block untuk visual
        mainSheet.appendRow([entry.key, entry.value, barChart]);
      }
      mainSheet.appendRow([]); // Spacing
      mainSheet.appendRow([]); // Spacing
      
      // 2. TACTICAL WORK ORDERS
      mainSheet.appendRow(['TACTICAL WORK ORDERS']);
      mainSheet.appendRow([
        'No',
        'WO',
        'Deskripsi',
        'Type WO',
        'PIC',
        'Category',
        'Status',
        'Created At',
      ]);

      int tacticalCount = 0;
      print('=== DEBUG TACTICAL DATA ===');
      print('Total tactical data: ${_cachedTacticalData.length}');
      
      for (var entry in _cachedTacticalData.entries) {
        final task = entry.value;
        print('Task: ${task['wo']} - Status: ${task['status']} - PIC: ${task['pic']}');
        
        if (task['wo']?.toString().isNotEmpty ?? false) {
          tacticalCount++;
          mainSheet.appendRow([
            tacticalCount,
            task['wo'] ?? '',
            task['desc'] ?? '',
            task['typeWO'] ?? '',
            task['pic'] ?? '',
            task['category'] ?? '',
            task['status'] ?? '',
            task['timestamp'] ?? task['createdAt'] ?? task['created_at'] ?? 'N/A',
          ]);
        }
      }
      
      print('Tactical count after filtering: $tacticalCount');
      
      // Summary Tactical
      mainSheet.appendRow(['Total Tactical WO', tacticalCount]);
      mainSheet.appendRow(['Debug: Total Tactical Data', _cachedTacticalData.length]);
      mainSheet.appendRow([]); // Spacing
      mainSheet.appendRow([]); // Spacing
      
      // 3. NON-TACTICAL WORK ORDERS
      mainSheet.appendRow(['NON-TACTICAL WORK ORDERS']);
      mainSheet.appendRow([
        'No',
        'WO',
        'Deskripsi',
        'Type WO',
        'PIC',
        'Category',
        'Status',
        'Created At',
      ]);

      int nontacticalCount = 0;
      print('=== DEBUG NON-TACTICAL DATA ===');
      print('Total nontactical data: ${_cachedNontacticalData.length}');
      
      for (var entry in _cachedNontacticalData.entries) {
        final task = entry.value;
        print('Task: ${task['wo']} - Status: ${task['status']} - PIC: ${task['pic']}');
        
        if (task['wo']?.toString().isNotEmpty ?? false) {
          nontacticalCount++;
          mainSheet.appendRow([
            nontacticalCount,
            task['wo'] ?? '',
            task['desc'] ?? '',
            task['typeWO'] ?? '',
            task['status'] ?? '',
            task['pic'] ?? '',
            task['category'] ?? '',
            task['timestamp'] ?? task['createdAt'] ?? task['created_at'] ?? 'N/A',
          ]);
        }
      }
      
      print('Non-tactical count after filtering: $nontacticalCount');
      
      // Summary Non-Tactical
      mainSheet.appendRow(['Total Non-Tactical WO', nontacticalCount]);
      mainSheet.appendRow(['Debug: Total Non-Tactical Data', _cachedNontacticalData.length]);
      mainSheet.appendRow([]); // Spacing
      
      // 4. GRAND TOTAL
      mainSheet.appendRow(['GRAND TOTAL WORK ORDERS', tacticalCount + nontacticalCount]);
      mainSheet.appendRow(['Debug: Expected Total', _cachedTacticalData.length + _cachedNontacticalData.length]);
      mainSheet.appendRow(['Debug: Filtered Total', tacticalCount + nontacticalCount]);
      
      // Print summary ke console
      print('=== EXCEL SUMMARY ===');
      print('Tactical: ${_cachedTacticalData.length} data, ${tacticalCount} valid WO');
      print('Non-Tactical: ${_cachedNontacticalData.length} data, ${nontacticalCount} valid WO');
      print('Grand Total: ${tacticalCount + nontacticalCount}');
      print('Expected Total: ${_cachedTacticalData.length + _cachedNontacticalData.length}');
      
      // Summary per kategori
      mainSheet.appendRow([]); // Spacing
      mainSheet.appendRow(['SUMMARY PER KATEGORI:']);
      mainSheet.appendRow(['Kategori', 'Total Data', 'Valid WO', 'Persentase Valid']);
      mainSheet.appendRow([
        'Tactical', 
        _cachedTacticalData.length, 
        tacticalCount, 
        '${_cachedTacticalData.length > 0 ? (tacticalCount / _cachedTacticalData.length * 100).toStringAsFixed(1) : 0}%'
      ]);
      mainSheet.appendRow([
        'Non-Tactical', 
        _cachedNontacticalData.length, 
        nontacticalCount, 
        '${_cachedNontacticalData.length > 0 ? (nontacticalCount / _cachedNontacticalData.length * 100).toStringAsFixed(1) : 0}%'
      ]);

      final List<int>? rawBytes = excelFile.encode();
      if (rawBytes == null) {
        throw Exception('Excel file encoding failed');
      }

      final Uint8List fileBytes = Uint8List.fromList(rawBytes);
      final fileName = 'Task_Management_${DateTime.now().millisecondsSinceEpoch}.xlsx';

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
                    text: 'File Excel Task Management - MONIKIN',
                    subject: 'Task Management - MONIKIN',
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


}

String normalizeStatus(String? status) {
  return StatusUtils.normalizeStatus(status);
}

class _AddTaskDialog extends StatefulWidget {
  @override
  State<_AddTaskDialog> createState() => _AddTaskDialogState();
}

class _AddTaskDialogState extends State<_AddTaskDialog> {
  final _formKey = GlobalKey<FormState>();
  final _woController = TextEditingController();
  final _descController = TextEditingController();
  final _picController = TextEditingController();
  
  String _selectedTypeWO = 'PM';
  String _selectedCategory = 'Common';

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Tambah Task Baru'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _woController,
              decoration: InputDecoration(
                labelText: 'Work Order',
                border: OutlineInputBorder(),
              ),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Work Order wajib diisi';
                }
                return null;
              },
            ),
            SizedBox(height: 12),
            TextFormField(
              controller: _descController,
              decoration: InputDecoration(
                labelText: 'Deskripsi',
                border: OutlineInputBorder(),
              ),
              maxLines: 2,
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'Deskripsi wajib diisi';
                }
                return null;
              },
            ),
            SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _selectedTypeWO,
              decoration: InputDecoration(
                labelText: 'Type WO',
                border: OutlineInputBorder(),
              ),
              items: ['PM', 'CM', 'PAM'].map((type) {
                return DropdownMenuItem(value: type, child: Text(type));
              }).toList(),
              onChanged: (value) {
                setState(() {
                  _selectedTypeWO = value!;
                });
              },
            ),
            SizedBox(height: 12),
            TextFormField(
              controller: _picController,
              decoration: InputDecoration(
                labelText: 'PIC',
                border: OutlineInputBorder(),
              ),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return 'PIC wajib diisi';
                }
                return null;
              },
            ),
            SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _selectedCategory,
              decoration: InputDecoration(
                labelText: 'Category',
                border: OutlineInputBorder(),
              ),
              items: ['Common', 'Boiler', 'Turbin'].map((category) {
                return DropdownMenuItem(value: category, child: Text(category));
              }).toList(),
              onChanged: (value) {
                setState(() {
                  _selectedCategory = value!;
                });
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Batal'),
        ),
        ElevatedButton(
          onPressed: () {
            if (_formKey.currentState!.validate()) {
              Navigator.pop(context, {
                'wo': _woController.text,
                'desc': _descController.text,
                'typeWO': _selectedTypeWO,
                'pic': _picController.text,
                'category': _selectedCategory,
              });
            }
          },
          child: Text('Tambah'),
        ),
      ],
    );
  }
}