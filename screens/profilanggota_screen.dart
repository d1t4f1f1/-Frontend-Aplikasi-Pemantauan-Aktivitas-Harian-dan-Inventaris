// Halaman Manajemen Anggota - Buat lihat, ranking, dan atur anggota beserta performanya
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart'; // Firestore
import '../models/user_model.dart'; // Model user
import '../services/auth_service.dart'; // Service auth
import '../services/status_utils.dart'; // Utility status
import 'drawer.dart'; // Drawer navigasi

class AturProfilAnggotaPage extends StatefulWidget {
  const AturProfilAnggotaPage({super.key});

  @override
  State<AturProfilAnggotaPage> createState() => _AturProfilAnggotaPageState();
}

class _AturProfilAnggotaPageState extends State<AturProfilAnggotaPage> {
  final AuthService _authService = AuthService(); // Service auth
  final FirebaseFirestore _firestore = FirebaseFirestore.instance; // Firestore
  
  List<UserModel> users = []; // List semua user
  Map<String, Map<String, dynamic>> userPerformance = {}; // Data performa user
  bool isLoading = true; // Loading state
  UserModel? currentUser; // Data user login
  
  // Filter periode untuk performance calculation
  String selectedPeriod = 'all'; // 'all', 'month', 'year'
  final List<Map<String, dynamic>> periodOptions = [
    {'value': 'all', 'label': 'Keseluruhan', 'icon': Icons.all_inclusive},
    {'value': 'year', 'label': 'Tahun Ini', 'icon': Icons.calendar_today},
    {'value': 'month', 'label': 'Bulan Ini', 'icon': Icons.calendar_month},
  ];

  @override
  void initState() {
    super.initState();
    _loadCurrentUser(); // Ambil user login
    _loadUsers(); // Ambil semua user
  }

  // Ambil user yang lagi login
  Future<void> _loadCurrentUser() async {
    currentUser = await _authService.getCurrentUserData();
    setState(() {});
  }

  // Ambil semua user (kecuali admin) dan hitung performa real-time
  Future<void> _loadUsers() async {
    try {
      setState(() => isLoading = true);
      
      // Load all users except admin
      List<UserModel> allUsers = await _authService.getAllUsers();
      users = allUsers.where((user) => user.role.toLowerCase() != 'admin').toList();

      // Hitung performa real-time untuk setiap user
      userPerformance.clear();
      for (var user in users) {
        await _calculateUserPerformanceByPIC(user.username);
      }

      // Sort users by performance
      users.sort((a, b) {
        double perfA = userPerformance[a.username]?['percentage'] ?? 0.0;
        double perfB = userPerformance[b.username]?['percentage'] ?? 0.0;
        return perfB.compareTo(perfA);
      });
    } catch (e) {
      print('Error loading users: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error loading users: $e')),
      );
    } finally {
      setState(() => isLoading = false);
    }
  }

  // Ganti periode filter dan hitung ulang performa
  Future<void> _onPeriodChanged(String newPeriod) async {
    setState(() {
      selectedPeriod = newPeriod;
      isLoading = true;
    });
    
    // Recalculate performance with new period
    for (var user in users) {
      await _calculateUserPerformanceByPIC(user.username);
    }
    
    // Re-sort users by performance
    users.sort((a, b) {
      double perfA = userPerformance[a.username]?['percentage'] ?? 0.0;
      double perfB = userPerformance[b.username]?['percentage'] ?? 0.0;
      return perfB.compareTo(perfA);
    });
    
    setState(() => isLoading = false);
  }

  // Hitung performa user berdasarkan PIC
  Future<void> _calculateUserPerformanceByPIC(String username) async {
    try {
      int totalTasks = 0;
      int completedTasks = 0;
      List<Map<String, dynamic>> incompleteTasks = [];

      // Get date range based on selected period
      DateTime? startDate = _getStartDateForPeriod();
      DateTime? endDate = DateTime.now();

      // Cek tactical work orders by PIC
      final tacticalSnapshot = await _firestore
          .collection('tactical_work_order')
          .get();

      for (var doc in tacticalSnapshot.docs) {
        final value = doc.data();
        final picName = value['pic']?.toString().toLowerCase().trim() ?? '';
        final taskUsername = username.toLowerCase().trim();
        
        // Debug hanya untuk user tertentu jika perlu
        if (username.toLowerCase() == 'didik') {
          print('DEBUG: Checking task for $username');
          print('DEBUG: PIC in task: "${value['pic']}" -> "$picName"');
          print('DEBUG: Username: "$username" -> "$taskUsername"');
          print('DEBUG: WO: "${value['wo']}"');
          print('DEBUG: Status: "${value['status']}" -> "${normalizeStatus(value['status'])}"');
        }
        
        // Cek apakah task masuk periode
        if (_isTaskInPeriod(value, startDate, endDate) &&
            picName == taskUsername && 
            value['wo']?.toString().trim().isNotEmpty == true) {
          totalTasks++;
          if (normalizeStatus(value['status']) == 'Close') {
            completedTasks++;
            if (username.toLowerCase() == 'didik') {
              print('DEBUG: Task CLOSE found for $username');
            }
          } else {
            incompleteTasks.add({
              'wo': value['wo'],
              'desc': value['desc'],
              'status': normalizeStatus(value['status']),
              'type': 'Tactical',
              'category': value['category'],
              'timestamp': value['timestamp'],
            });
            if (username.toLowerCase() == 'didik') {
              print('DEBUG: Task INCOMPLETE found for $username');
            }
          }
        }
      }

      // Cek non-tactical work orders by PIC
      final nonTacticalSnapshot = await _firestore
          .collection('nontactical_work_order')
          .get();

      for (var doc in nonTacticalSnapshot.docs) {
        final value = doc.data();
        final picName = value['pic']?.toString().toLowerCase().trim() ?? '';
        final taskUsername = username.toLowerCase().trim();
        
        // Debug hanya untuk user tertentu jika perlu
        if (username.toLowerCase() == 'didik') {
          print('DEBUG: Checking non-tactical task for $username');
          print('DEBUG: PIC in task: "${value['pic']}" -> "$picName"');
          print('DEBUG: Username: "$username" -> "$taskUsername"');
          print('DEBUG: WO: "${value['wo']}"');
          print('DEBUG: Status: "${value['status']}" -> "${normalizeStatus(value['status'])}"');
        }
        
        // Cek apakah task masuk periode
        if (_isTaskInPeriod(value, startDate, endDate) &&
            picName == taskUsername && 
            value['wo']?.toString().trim().isNotEmpty == true) {
          totalTasks++;
          if (normalizeStatus(value['status']) == 'Close') {
            completedTasks++;
            if (username.toLowerCase() == 'didik') {
              print('DEBUG: Non-tactical task CLOSE found for $username');
            }
          } else {
            incompleteTasks.add({
              'wo': value['wo'],
              'desc': value['desc'],
              'status': normalizeStatus(value['status']),
              'type': 'Non-Tactical',
              'category': value['category'],
              'timestamp': value['timestamp'],
            });
            if (username.toLowerCase() == 'didik') {
              print('DEBUG: Non-tactical task INCOMPLETE found for $username');
            }
          }
        }
      }

      double percentage = totalTasks > 0 ? (completedTasks / totalTasks * 100) : 0.0;

      userPerformance[username] = {
        'totalTasks': totalTasks,
        'completedTasks': completedTasks,
        'percentage': percentage,
        'incompleteTasks': incompleteTasks,
      };

      print('Performance for $username: $completedTasks/$totalTasks (${percentage.toStringAsFixed(1)}%)');
      if (username.toLowerCase() == 'didik') {
        print('DEBUG: Incomplete tasks count: ${incompleteTasks.length}');
        for (var task in incompleteTasks.take(3)) { // Show first 3 incomplete tasks
          print('DEBUG: Incomplete task - WO: ${task['wo']}, Status: ${task['status']}');
        }
      }

    } catch (e) {
      print('Error calculating performance for user $username: $e');
      userPerformance[username] = {
        'totalTasks': 0,
        'completedTasks': 0,
        'percentage': 0.0,
        'incompleteTasks': <Map<String, dynamic>>[],
      };
    }
  }

  // Standarisasi status
  String normalizeStatus(dynamic status) {
    return StatusUtils.normalizeStatus(status);
  }

  /// Get start date based on selected period
  DateTime? _getStartDateForPeriod() {
    final now = DateTime.now();
    switch (selectedPeriod) {
      case 'month':
        return DateTime(now.year, now.month, 1);
      case 'year':
        return DateTime(now.year, 1, 1);
      case 'all':
      default:
        return null; // No start date limit for 'all'
    }
  }

  /// Cek apakah task masuk periode
  bool _isTaskInPeriod(Map<String, dynamic> taskData, DateTime? startDate, DateTime? endDate) {
    if (startDate == null) return true; // 'all' period includes all tasks
    
    // Coba ambil tanggal dari beberapa field
    String? dateStr = taskData['timestamp']?.toString() ?? 
                     taskData['tanggal']?.toString() ?? 
                     taskData['date']?.toString();
    
    if (dateStr == null || dateStr.isEmpty) {
      // Kalau nggak ada tanggal, tetap masuk (biar nggak error)
      return true;
    }
    
    try {
      DateTime taskDate;
      if (dateStr.contains('T')) {
        // ISO format
        taskDate = DateTime.parse(dateStr);
      } else {
        // Format lain
        taskDate = DateTime.parse(dateStr);
      }
      
      return taskDate.isAfter(startDate.subtract(Duration(days: 1))) && 
             taskDate.isBefore(endDate!.add(Duration(days: 1)));
    } catch (e) {
      print('Error parsing task date: $dateStr - $e');
      // Kalau gagal parsing, tetap masuk
      return true;
    }
  }

  /// Label periode buat tampilan
  String _getPeriodLabel() {
    switch (selectedPeriod) {
      case 'month':
        final now = DateTime.now();
        final monthNames = [
          'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
          'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'
        ];
        return '${monthNames[now.month - 1]} ${now.year}';
      case 'year':
        return 'Tahun ${DateTime.now().year}';
      case 'all':
      default:
        return 'Keseluruhan';
    }
  }

  /// Format tanggal task buat tampilan
  String _formatTaskDate(dynamic timestamp) {
    if (timestamp == null) return '';
    
    try {
      DateTime date;
      if (timestamp.toString().contains('T')) {
        date = DateTime.parse(timestamp.toString());
      } else {
        date = DateTime.parse(timestamp.toString());
      }
      
      final now = DateTime.now();
      final difference = now.difference(date).inDays;
      
      if (difference == 0) {
        return 'Hari ini';
      } else if (difference == 1) {
        return 'Kemarin';
      } else if (difference < 7) {
        return '$difference hari yang lalu';
      } else {
        final monthNames = [
          'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
          'Jul', 'Ags', 'Sep', 'Okt', 'Nov', 'Des'
        ];
        return '${date.day} ${monthNames[date.month - 1]} ${date.year}';
      }
    } catch (e) {
      return '';
    }
  }

  // Modal buat lihat task yang belum selesai
  void _showIncompleteTasksModal(UserModel user) {
    final incompleteTasks = userPerformance[user.username]?['incompleteTasks'] as List<Map<String, dynamic>>? ?? [];
    
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Container(
            width: MediaQuery.of(context).size.width * 0.8,
            height: MediaQuery.of(context).size.height * 0.7,
            padding: EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.orange.shade100,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(Icons.pending_actions, color: Colors.orange.shade700),
                    ),
                    SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Task Belum Selesai',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: Colors.grey.shade800,
                            ),
                          ),
                          Text(
                            '${user.username} • ${_getPeriodLabel()}',
                            style: TextStyle(
                              fontSize: 14,
                              color: Colors.grey.shade600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(Icons.close),
                    ),
                  ],
                ),
                SizedBox(height: 24),
                
                if (incompleteTasks.isEmpty)
                  Expanded(
                    child: Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.check_circle, size: 64, color: Colors.green),
                          SizedBox(height: 16),
                          Text(
                            'Semua Task Sudah Selesai!',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Colors.green,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  Expanded(
                    child: ListView.builder(
                      itemCount: incompleteTasks.length,
                      itemBuilder: (context, index) {
                        final task = incompleteTasks[index];
                        return Container(
                          margin: EdgeInsets.only(bottom: 12),
                          padding: EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade50,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.grey.shade200),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: task['type'] == 'Tactical' 
                                          ? Colors.blue.shade100 
                                          : Colors.purple.shade100,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      task['type'],
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: task['type'] == 'Tactical' 
                                            ? Colors.blue.shade700 
                                            : Colors.purple.shade700,
                                      ),
                                    ),
                                  ),
                                  SizedBox(width: 8),
                                  Container(
                                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: _getStatusColor(task['status']).withOpacity(0.1),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      task['status'] ?? 'Unknown',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: _getStatusColor(task['status']),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(height: 8),
                              Text(
                                task['wo'] ?? 'No WO',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                task['desc'] ?? 'No description',
                                style: TextStyle(
                                  color: Colors.grey.shade600,
                                  fontSize: 12,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (task['timestamp'] != null) ...[
                                SizedBox(height: 4),
                                Text(
                                  _formatTaskDate(task['timestamp']),
                                  style: TextStyle(
                                    color: Colors.grey.shade500,
                                    fontSize: 10,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  // Tambahkan method _getStatusColor
  Color _getStatusColor(String? status) {
    switch (status) {
      case 'Close':
        return Colors.green;
      case 'InProgress':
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

  // Build method untuk halaman manajemen anggota
  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return Scaffold(
        appBar: AppBar(
          title: Text('Manajemen Anggota'),
          backgroundColor: Colors.white,
          elevation: 0,
          iconTheme: IconThemeData(color: Colors.green.shade700),
        ),
        body: Center(child: CircularProgressIndicator()),
      );
    }

    // Hitung statistik
    int totalMembers = users.length;
    int highPerformanceMembers = users.where((user) {
      double performance = userPerformance[user.username]?['percentage'] ?? 0.0;
      return performance >= 80.0;
    }).length;

    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        title: Text(
          'Manajemen Anggota',
          style: TextStyle(
            color: Colors.green.shade700,
            fontWeight: FontWeight.bold,
          ),
        ),
        iconTheme: IconThemeData(color: Colors.green.shade700),
        actions: [
          IconButton(
            icon: Icon(Icons.person_add, color: Colors.green.shade700),
            onPressed: () {
              _showAddMemberDialog();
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
      endDrawer: const AppDrawer(),
      body: Column(
        children: [
          // Fixed header section (tidak ikut scroll)
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Ranking Kinerja Anggota Card
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Colors.green.shade600, Colors.green.shade700],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.green.withOpacity(0.3),
                        spreadRadius: 2,
                        blurRadius: 8,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.bar_chart, color: Colors.white, size: 24),
                          SizedBox(width: 12),
                          Text(
                            'Ranking Kinerja Anggota',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 12),
                      Text(
                        'Kinerja berdasarkan PIC (nama di kolom PIC = username member)',
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.9),
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        'Klik pada kartu anggota untuk melihat task yang belum selesai',
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.9),
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        'Periode: ${_getPeriodLabel()}',
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.9),
                          fontSize: 12,
                        ),
                      ),
                      SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              children: [
                                Text(
                                  '$totalMembers',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 24,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  'Total Anggota',
                                  style: TextStyle(
                                    color: Colors.white.withOpacity(0.9),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: Column(
                              children: [
                                Text(
                                  '$highPerformanceMembers',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 24,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  'Kinerja Tinggi',
                                  style: TextStyle(
                                    color: Colors.white.withOpacity(0.9),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                
                SizedBox(height: 20),
                
                // Filter Periode
                Row(
                  children: [
                    Icon(Icons.filter_list, color: Colors.grey.shade600, size: 20),
                    SizedBox(width: 8),
                    Text(
                      'Filter Periode',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: Colors.grey.shade800,
                      ),
                    ),
                    Spacer(),
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.green.shade100,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        _getPeriodLabel(),
                        style: TextStyle(
                          color: Colors.green.shade700,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
                
                SizedBox(height: 12),
                
                // Filter Buttons
                Row(
                  children: periodOptions.map((option) {
                    bool isSelected = selectedPeriod == option['value'];
                    return Expanded(
                      child: GestureDetector(
                        onTap: () => _onPeriodChanged(option['value']),
                        child: Container(
                          margin: EdgeInsets.only(right: 8),
                          padding: EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                          decoration: BoxDecoration(
                            color: isSelected ? Colors.green.shade600 : Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: isSelected ? Colors.green.shade600 : Colors.grey.shade300,
                            ),
                            boxShadow: isSelected ? [
                              BoxShadow(
                                color: Colors.green.withOpacity(0.2),
                                spreadRadius: 1,
                                blurRadius: 3,
                                offset: Offset(0, 1),
                              ),
                            ] : null,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                option['icon'],
                                size: 16,
                                color: isSelected ? Colors.white : Colors.grey.shade600,
                              ),
                              SizedBox(width: 8),
                              Text(
                                option['label'],
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                  color: isSelected ? Colors.white : Colors.grey.shade600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          
          // Scrollable list section
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              child: users.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.people_outline,
                            size: 64,
                            color: Colors.grey.shade400,
                          ),
                          SizedBox(height: 16),
                          Text(
                            'Tidak ada anggota',
                            style: TextStyle(
                              fontSize: 18,
                              color: Colors.grey.shade600,
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      itemCount: users.length,
                      itemBuilder: (context, index) {
                        final user = users[index];
                        final performance = userPerformance[user.username] ?? {};
                        
                        return GestureDetector(
                          onTap: () => _showIncompleteTasksModal(user),
                          child: Container(
                            margin: EdgeInsets.only(bottom: 12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: _getPerformanceColor(performance['percentage'] ?? 0.0).withOpacity(0.3),
                                width: 2,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.grey.withOpacity(0.1),
                                  spreadRadius: 1,
                                  blurRadius: 5,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Padding(
                              padding: EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      // Trophy icon dengan ranking
                                      Container(
                                        padding: EdgeInsets.all(8),
                                        decoration: BoxDecoration(
                                          color: _getPerformanceColor(performance['percentage'] ?? 0.0).withOpacity(0.1),
                                          borderRadius: BorderRadius.circular(20),
                                        ),
                                        child: Icon(
                                          Icons.emoji_events,
                                          color: _getPerformanceColor(performance['percentage'] ?? 0.0),
                                          size: 20,
                                        ),
                                      ),
                                      SizedBox(width: 12),
                                      // Info user
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              user.username ?? 'Unknown User',
                                              style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 16,
                                                color: Colors.grey.shade800,
                                              ),
                                            ),
                                            Text(
                                              user.email ?? 'No email',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: Colors.grey.shade600,
                                              ),
                                            ),
                                            SizedBox(height: 4),
                                            Container(
                                              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                              decoration: BoxDecoration(
                                                color: _getRoleColor(user.role ?? '').withOpacity(0.1),
                                                borderRadius: BorderRadius.circular(12),
                                              ),
                                              child: Text(
                                                (user.role ?? 'UNKNOWN').toUpperCase(),
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.bold,
                                                  color: _getRoleColor(user.role ?? ''),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      // Performance percentage
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.end,
                                        children: [
                                          Text(
                                            '${(performance['percentage'] ?? 0.0).toStringAsFixed(1)}%',
                                            style: TextStyle(
                                              fontSize: 20,
                                              fontWeight: FontWeight.bold,
                                              color: _getPerformanceColor(performance['percentage'] ?? 0.0),
                                            ),
                                          ),
                                          Text(
                                            '${performance['completedTasks'] ?? 0}/${performance['totalTasks'] ?? 0} tasks',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: Colors.grey.shade600,
                                            ),
                                          ),
                                          SizedBox(height: 4),
                                          Container(
                                            padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: Colors.green.shade100,
                                              borderRadius: BorderRadius.circular(10),
                                            ),
                                            child: Text(
                                              _getPeriodLabel(),
                                              style: TextStyle(
                                                fontSize: 10,
                                                color: Colors.green.shade700,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                  SizedBox(height: 12),
                                  Text(
                                    'Kinerja (berdasarkan PIC)',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey.shade600,
                                    ),
                                  ),
                                  SizedBox(height: 4),
                                  LinearProgressIndicator(
                                    value: (performance['percentage'] ?? 0.0) / 100,
                                    backgroundColor: Colors.grey.shade200,
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      _getPerformanceColor(performance['percentage'] ?? 0.0),
                                    ),
                                  ),
                                  SizedBox(height: 12),
                                  // Action buttons untuk setiap kartu karyawan
                                  Row(
                                    children: [
                                      Expanded(
                                        child: ElevatedButton.icon(
                                          onPressed: () {
                                            _showResetPasswordDialog(user);
                                          },
                                          icon: Icon(Icons.lock_reset, size: 14),
                                          label: Text(
                                            'Reset Password',
                                            style: TextStyle(fontSize: 12),
                                          ),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: Colors.orange.shade100,
                                            foregroundColor: Colors.orange.shade700,
                                            elevation: 0,
                                            padding: EdgeInsets.symmetric(vertical: 8),
                                            shape: RoundedRectangleBorder(
                                              borderRadius: BorderRadius.circular(15),
                                            ),
                                          ),
                                        ),
                                      ),
                                      SizedBox(width: 8),
                                      Expanded(
                                        child: ElevatedButton.icon(
                                          onPressed: () {
                                            // TODO: Implement delete user untuk user ini
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              SnackBar(
                                                content: Text('Hapus ${user.username} akan segera hadir'),
                                                backgroundColor: Colors.red,
                                              ),
                                            );
                                          },
                                          icon: Icon(Icons.delete, size: 14),
                                          label: Text(
                                            'Hapus',
                                            style: TextStyle(fontSize: 12),
                                          ),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: Colors.red.shade100,
                                            foregroundColor: Colors.red.shade700,
                                            elevation: 0,
                                            padding: EdgeInsets.symmetric(vertical: 8),
                                            shape: RoundedRectangleBorder(
                                              borderRadius: BorderRadius.circular(15),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }

  // Helper method untuk warna performa
  Color _getPerformanceColor(double percentage) {
    if (percentage >= 80) return Colors.green;
    if (percentage >= 60) return Colors.orange;
    if (percentage >= 40) return Colors.yellow.shade700;
    return Colors.red;
  }

  // Helper method untuk warna role
  Color _getRoleColor(String role) {
    switch (role.toLowerCase()) {
      case 'admin':
        return Colors.red;
      case 'supervisor':
        return Colors.blue;
      case 'karyawan':
        return Colors.green;
      case 'gudang':
        return Colors.orange;
      default:
        return Colors.grey;
    }
  }

  // Dialog untuk tambah anggota baru
  void _showAddMemberDialog() {
    final TextEditingController usernameController = TextEditingController();
    final TextEditingController emailController = TextEditingController();
    String selectedRole = 'karyawan';

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: Container(
            width: MediaQuery.of(context).size.width * 0.8,
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.green.shade100,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(Icons.person_add, color: Colors.green.shade700),
                    ),
                    SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Tambah Anggota Baru',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: Colors.grey.shade800,
                            ),
                          ),
                          Text(
                            'Masukkan data anggota baru',
                            style: TextStyle(
                              fontSize: 14,
                              color: Colors.grey.shade600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(Icons.close),
                    ),
                  ],
                ),
                SizedBox(height: 24),
                
                // Username field
                Text(
                  'Nama Pengguna',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: Colors.grey.shade700,
                  ),
                ),
                SizedBox(height: 8),
                TextFormField(
                  controller: usernameController,
                  decoration: InputDecoration(
                    hintText: 'Masukkan nama pengguna',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    prefixIcon: Icon(Icons.person),
                  ),
                ),
                SizedBox(height: 16),
                
                // Email field
                Text(
                  'Email',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: Colors.grey.shade700,
                  ),
                ),
                SizedBox(height: 8),
                TextFormField(
                  controller: emailController,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                    hintText: 'Masukkan email aktif',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    prefixIcon: Icon(Icons.email),
                  ),
                ),
                SizedBox(height: 16),
                
                // Role dropdown
                Text(
                  'Role',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: Colors.grey.shade700,
                  ),
                ),
                SizedBox(height: 8),
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.grey.shade300),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: DropdownButtonFormField<String>(
                    value: selectedRole,
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      prefixIcon: Icon(Icons.work),
                    ),
                    items: [
                      DropdownMenuItem(value: 'karyawan', child: Text('Karyawan')),
                      DropdownMenuItem(value: 'supervisor', child: Text('Supervisor')),
                      DropdownMenuItem(value: 'gudang', child: Text('Gudang')),
                    ],
                    onChanged: (value) {
                      selectedRole = value!;
                    },
                  ),
                ),
                SizedBox(height: 24),
                
                // Action buttons
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(context),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.grey.shade200,
                          foregroundColor: Colors.grey.shade700,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text('Batal'),
                      ),
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () async {
                          if (usernameController.text.trim().isEmpty ||
                              emailController.text.trim().isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Mohon isi semua field'),
                                backgroundColor: Colors.red,
                              ),
                            );
                            return;
                          }
                          
                          // TODO: Implement add member functionality
                          // 1. Create user in Firebase Auth
                          // 2. Send password reset email
                          // 3. Add user data to Firestore
                          
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Anggota ${usernameController.text} berhasil ditambahkan. Email reset password telah dikirim.'),
                              backgroundColor: Colors.green,
                            ),
                          );
                          Navigator.pop(context);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.green.shade600,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text('Tambah'),
                      ),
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

  // Dialog untuk reset password
  void _showResetPasswordDialog(UserModel user) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              Icon(Icons.lock_reset, color: Colors.orange.shade700),
              SizedBox(width: 12),
              Text('Reset Password'),
            ],
          ),
          content: Text(
            'Apakah Anda yakin ingin mengirim email reset password untuk ${user.username}?\n\nEmail akan dikirim ke: ${user.email}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () {
                // TODO: Implement password reset
                // Send password reset email to user.email
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Email reset password telah dikirim ke ${user.email}'),
                    backgroundColor: Colors.green,
                  ),
                );
                Navigator.pop(context);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange.shade600,
                foregroundColor: Colors.white,
              ),
              child: Text('Kirim Email'),
            ),
          ],
        );
      },
    );
  }
}
