// Halaman History - Buat lihat rekap dan grafik status semua work order
import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart'; // Buat chart
import 'package:cloud_firestore/cloud_firestore.dart'; // Firestore
import '../services/status_utils.dart'; // Utility status
import 'drawer.dart'; // Drawer navigasi

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});

  @override
  _HistoryPageState createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  String selectedYear = '2025'; // Tahun yang dipilih
  String selectedMonth = ''; // Bulan yang dipilih
  bool hasData = false; // Ada data atau nggak
  List<Map<String, dynamic>> workOrderData = []; // Semua data WO
  List<Map<String, dynamic>> tacticalData = []; // Data tactical
  List<Map<String, dynamic>> nonTacticalData = []; // Data non-tactical
  List<Map<String, dynamic>> monthlyData = []; // Data per bulan

  final List<String> years = ['2023', '2024', '2025']; // Pilihan tahun
  final List<String> months = [
    'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
    'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember',
  ];

  @override
  void initState() {
    super.initState();
    // Set bulan & tahun ke sekarang
    DateTime now = DateTime.now();
    selectedYear = now.year.toString();
    selectedMonth = months[now.month - 1]; // Array bulan mulai dari 0
    _loadDataFromFirestore(); // Ambil data dari Firestore
  }

  // Ambil data dari Firestore
  Future<void> _loadDataFromFirestore() async {
    try {
      print('Loading data from Firestore...');
      workOrderData.clear();
      
      // Ambil dari koleksi tactical & nontactical
      await _loadFromCollection('tactical_work_order');
      await _loadFromCollection('nontactical_work_order');
      
      print('Total data loaded: ${workOrderData.length}');
      
      setState(() {
        _filterDataByMonthYear(); // Filter data sesuai bulan & tahun
        hasData = monthlyData.isNotEmpty;
      });
    } catch (e) {
      print('Error loading data from Firestore: $e');
    }
  }

  // Ambil data dari satu koleksi
  Future<void> _loadFromCollection(String collectionName) async {
    try {
      final snapshot = await FirebaseFirestore.instance.collection(collectionName).get();
      print('📊 Loading from collection: $collectionName, found ${snapshot.docs.length} documents');
      
      for (var doc in snapshot.docs) {
        Map<String, dynamic> docData = doc.data();
        print('📄 Document from $collectionName: ${doc.id}');
        print('🔑 Document data keys: ${docData.keys.toList()}');
        
        // Cek valid nggaknya data WO
        if (docData.containsKey('wo') || docData.containsKey('desc')) {
          // Tambahin info koleksi ke data
          docData['collection_type'] = collectionName;
          var normalizedData = _normalizeData(docData);
          workOrderData.add(normalizedData);
          print('✅ Added to workOrderData: ${normalizedData['wo']} (${normalizedData['jenis_wo']})');
        } else {
          print('❌ Skipped document ${doc.id} - no wo or desc field');
        }
      }
    } catch (e) {
      print('❌ Error loading from collection $collectionName: $e');
    }
  }

  // Biar field data konsisten
  Map<String, dynamic> _normalizeData(Map<String, dynamic> data) {
    Map<String, dynamic> normalized = Map.from(data);
    
    // Status distandarisasi
    normalized['status'] = StatusUtils.normalizeStatus(normalized['status']);
    
    // Tanggal distandarisasi
    if (normalized['timestamp'] != null && normalized['tanggal'] == null) {
      normalized['tanggal'] = normalized['timestamp'];
    }
    
    // Tentukan jenis WO
    String collectionType = normalized['collection_type'] ?? '';
    String typeWO = normalized['typeWO']?.toString().toUpperCase() ?? '';
    
    print('🔍 Normalizing data: collectionType=$collectionType, typeWO=$typeWO');
    
    if (collectionType == 'tactical_work_order' || typeWO == 'PM' || typeWO == 'CM') {
      normalized['jenis_wo'] = 'Tactical';
      print('✅ Classified as Tactical');
    } else if (collectionType == 'nontactical_work_order' || typeWO == 'PAM') {
      normalized['jenis_wo'] = 'Non-Tactical';
      print('✅ Classified as Non-Tactical');
    } else {
      normalized['jenis_wo'] = 'Unknown';
      print('⚠️ Classified as Unknown');
    }
    
    // Pastikan field penting ada
    normalized['wo'] = normalized['wo'] ?? 'N/A';
    normalized['desc'] = normalized['desc'] ?? 'No description';
    
    print('📊 Normalized data: wo=${normalized['wo']}, status=${normalized['status']}, jenis=${normalized['jenis_wo']}, tanggal=${normalized['tanggal']}');
    
    return normalized;
  }

  // Filter data sesuai bulan & tahun yang dipilih
  void _filterDataByMonthYear() {
    tacticalData.clear();
    nonTacticalData.clear();
    monthlyData.clear();
    
    int monthNumber = months.indexOf(selectedMonth) + 1;
    print('🔍 Filtering for: $selectedYear-$monthNumber ($selectedMonth)');
    print('📊 Total workOrderData to filter: ${workOrderData.length}');
    
    for (var data in workOrderData) {
      String? dateStr = data['tanggal']?.toString() ?? data['timestamp']?.toString();
      String wo = data['wo']?.toString() ?? 'N/A';
      String jenis = data['jenis_wo']?.toString() ?? 'Unknown';
      
      print('📅 Processing WO: $wo, jenis: $jenis, dateStr: $dateStr');
      
      if (dateStr != null) {
        try {
          DateTime date;
          if (dateStr.contains('T')) {
            // ISO format
            date = DateTime.parse(dateStr);
          } else {
            // Format lain
            date = DateTime.parse(dateStr);
          }
          
          print('📅 Parsed date: ${date.year}-${date.month}-${date.day} for WO: $wo');
          
          if (date.year.toString() == selectedYear && date.month == monthNumber) {
            monthlyData.add(data);
            print('✅ Added to monthlyData: $wo (${date.year}-${date.month})');
            
            String jenisLower = jenis.toLowerCase();
            print('🔍 Processing jenis_wo: "$jenisLower" for WO: $wo');
            
            if (jenisLower.contains('tactical')) {
              tacticalData.add(data);
              print('✅ Added to tactical: $wo');
            } else if (jenisLower.contains('non-tactical') || jenisLower.contains('nontactical')) {
              nonTacticalData.add(data);
              print('✅ Added to non-tactical: $wo');
            } else {
              // Default ke non-tactical kalau nggak jelas
              nonTacticalData.add(data);
              print('⚠️ Added to non-tactical (default): $wo - jenis: "$jenis"');
            }
          } else {
            print('❌ Skipped WO: $wo - date ${date.year}-${date.month} doesn\'t match filter ${selectedYear}-${monthNumber}');
          }
        } catch (e) {
          print('❌ Error parsing date: $dateStr for WO: $wo - $e');
        }
      } else {
        print('❌ Missing date field in data: $wo');
      }
    }
    
    print('📊 Results for $selectedMonth $selectedYear:');
    print('- Monthly data: ${monthlyData.length}');
    print('- Tactical: ${tacticalData.length}');
    print('- Non-tactical: ${nonTacticalData.length}');
    // Tambahkan log isi nonTacticalData
    print('Isi nonTacticalData setelah filter:');
    for (var item in nonTacticalData) {
      print('WO: \'${item['wo']}\', status: \'${item['status']}\', jenis_wo: \'${item['jenis_wo']}\', tanggal: \'${item['tanggal']}\'');
    }
  }

  // Hitung jumlah status buat chart
  Map<String, int> _getStatusCounts(List<Map<String, dynamic>> data) {
    // Tambahkan log status
    print('Status yang akan dihitung di pie chart:');
    for (var item in data) {
      print('WO: \'${item['wo']}\', status: \'${item['status']}\'');
    }
    Map<String, int> counts = {'Close': 0, 'Inprogress': 0, 'Reschedule': 0, 'WMatt': 0, 'WShutt': 0, 'Pilih Status': 0};
    
    for (var item in data) {
      String status = StatusUtils.normalizeStatus(item['status']);
      if (counts.containsKey(status)) {
        counts[status] = counts[status]! + 1;
      } else {
        print('Unknown status found: $status');
        counts['Pilih Status'] = counts['Pilih Status']! + 1; // Default ke Pilih Status
      }
    }
    
    print('Status counts: $counts');
    return counts;
  }

  // Bikin data buat bar chart
  List<BarChartGroupData> _generateBarChartData(Map<String, int> statusCounts) {
    return [
      BarChartGroupData(
        x: 0,
        barRods: [BarChartRodData(toY: statusCounts['Close']!.toDouble(), color: Colors.green, width: 20)],
      ),
      BarChartGroupData(
        x: 1,
        barRods: [BarChartRodData(toY: statusCounts['Reschedule']!.toDouble(), color: Colors.red, width: 20)],
      ),
      BarChartGroupData(
        x: 2,
        barRods: [BarChartRodData(toY: statusCounts['Inprogress']!.toDouble(), color: Colors.orange, width: 20)],
      ),
      BarChartGroupData(
        x: 3,
        barRods: [BarChartRodData(toY: statusCounts['WMatt']!.toDouble(), color: Colors.amber, width: 20)],
      ),
      BarChartGroupData(
        x: 4,
        barRods: [BarChartRodData(toY: statusCounts['WShutt']!.toDouble(), color: Colors.blue, width: 20)],
      ),
      BarChartGroupData(
        x: 5,
        barRods: [BarChartRodData(toY: statusCounts['Pilih Status']!.toDouble(), color: Colors.grey, width: 20)],
      ),
    ];
  }

  // Bikin data buat pie chart
  List<PieChartSectionData> _generatePieChartData(Map<String, int> statusCounts) {
    int total = statusCounts.values.reduce((a, b) => a + b);
    // PATCH: Kalau total == 0, tetap tampilkan satu section 'Pilih Status' biar nggak kosong
    if (total == 0) {
      return [
        PieChartSectionData(
          color: Colors.grey,
          value: 1,
          title: 'Pilih Status\n(0)',
          titleStyle: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.white),
          radius: 80,
        )
      ];
    }
    List<PieChartSectionData> sections = [];
    statusCounts.forEach((status, count) {
      if (count > 0) {
        Color color;
        switch (status) {
          case 'Close':
            color = Colors.green;
            break;
          case 'Inprogress':
            color = Colors.orange;
            break;
          case 'Reschedule':
            color = Colors.red;
            break;
          case 'WMatt':
            color = Colors.amber;
            break;
          case 'WShutt':
            color = Colors.blue;
            break;
          case 'Pilih Status':
            color = Colors.grey;
            break;
          default:
            color = Colors.grey;
        }
        double percentage = (count / total * 100);
        sections.add(PieChartSectionData(
          color: color,
          value: percentage,
          title: '${percentage.toStringAsFixed(1)}%\n$status\n($count)',
          titleStyle: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.white),
          radius: 80,
        ));
      }
    });
    return sections;
  }

  @override
  Widget build(BuildContext context) {
    Map<String, int> yearlyStatusCounts = _getStatusCounts(workOrderData);
    Map<String, int> monthlyStatusCounts = _getStatusCounts(monthlyData);
    
    // Debug: Print current selected month and year
    print('Current selected month: $selectedMonth, year: $selectedYear');
    
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'History Pekerjaan',
          style: TextStyle(color: Color(0xFF4CAF50)),
        ),
        backgroundColor: Colors.white,
        iconTheme: IconThemeData(color: Colors.black),
      ),
      endDrawer: AppDrawer(),
      body: RefreshIndicator(
        onRefresh: _loadDataFromFirestore,
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: ListView(
            children: [
              // Pilih Tahun dan Bulan
              Text(
                'Pilih Tahun dan Bulan',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF4CAF50),
                ),
              ),
              SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: selectedYear,
                      items: years.map((year) {
                        return DropdownMenuItem(
                          value: year,
                          child: Text(year),
                        );
                      }).toList(),
                      onChanged: (value) {
                        setState(() {
                          selectedYear = value!;
                          _filterDataByMonthYear();
                          hasData = monthlyData.isNotEmpty;
                        });
                        print('Year changed to: $selectedYear');
                      },
                      decoration: InputDecoration(
                        labelText: 'Pilih Tahun',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 16),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: selectedMonth,
                      items: months.map((month) {
                        return DropdownMenuItem(
                          value: month,
                          child: Text(month),
                        );
                      }).toList(),
                      onChanged: (value) {
                        setState(() {
                          selectedMonth = value!;
                          _filterDataByMonthYear();
                          hasData = monthlyData.isNotEmpty;
                        });
                        print('Month changed to: $selectedMonth');
                      },
                      decoration: InputDecoration(
                        labelText: 'Pilih Bulan',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 30),
              
              // Info jumlah data
              Container(
                padding: EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: hasData ? Colors.green.shade50 : Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: hasData ? Colors.green.shade200 : Colors.orange.shade200),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hasData 
                        ? 'Data ditemukan untuk $selectedMonth $selectedYear:'
                        : 'Tidak ada data untuk $selectedMonth $selectedYear',
                      style: TextStyle(
                        color: hasData ? Colors.green.shade700 : Colors.orange.shade700,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    if (hasData) ...[
                      SizedBox(height: 8),
                      Text(
                        '• Total: ${monthlyData.length} work orders\n'
                        '• Tactical WO: ${tacticalData.length}\n'
                        '• Non-Tactical WO: ${nonTacticalData.length}',
                        style: TextStyle(
                          color: Colors.green.shade600,
                          fontSize: 14,
                        ),
                      ),
                    ],
                    SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                      onPressed: _loadDataFromFirestore,
                      icon: Icon(Icons.refresh, size: 16),
                      label: Text('Refresh Data'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Color(0xFF4CAF50),
                        foregroundColor: Colors.white,
                      ),
                          ),
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () {
                              print('🔍 DEBUG: Current data summary');
                              print('📊 Total workOrderData: ${workOrderData.length}');
                              print('📅 Selected month: $selectedMonth, year: $selectedYear');
                              print('📊 Monthly data: ${monthlyData.length}');
                              print('📊 Tactical data: ${tacticalData.length}');
                              print('📊 Non-tactical data: ${nonTacticalData.length}');
                              
                              // Print first few items for debugging
                              print('📄 First 3 workOrderData items:');
                              for (int i = 0; i < workOrderData.length && i < 3; i++) {
                                var item = workOrderData[i];
                                print('  ${i+1}. WO: ${item['wo']}, jenis: ${item['jenis_wo']}, date: ${item['tanggal']}');
                              }
                            },
                            icon: Icon(Icons.bug_report, size: 16),
                            label: Text('Debug Info'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.orange,
                              foregroundColor: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              SizedBox(height: 30),

              // Grafik Tahunan
              _buildChartSection(
                'Grafik Tahunan - Semua Data ($selectedYear)',
                yearlyStatusCounts,
                workOrderData.isNotEmpty,
              ),
              
              SizedBox(height: 30),
              
              // Diagram Lingkaran Tahunan
              _buildPieChartSection(
                'Diagram Lingkaran Tahunan - Semua Data ($selectedYear)',
                yearlyStatusCounts,
                workOrderData.isNotEmpty,
              ),
              
              SizedBox(height: 30),

              // Tactical WO Table
              _buildTableSection('Tactical WO', tacticalData),
              
              SizedBox(height: 30),
              
              // Grafik Bulanan
              _buildChartSection(
                'Grafik Bulanan - ${selectedMonth.isNotEmpty ? selectedMonth : 'Bulan'} ${selectedYear.isNotEmpty ? selectedYear : 'Tahun'}',
                monthlyStatusCounts,
                hasData,
              ),
              
              SizedBox(height: 30),
              
              // Diagram Lingkaran Bulanan
              _buildPieChartSection(
                'Diagram Lingkaran Bulanan - ${selectedMonth.isNotEmpty ? selectedMonth : 'Bulan'} ${selectedYear.isNotEmpty ? selectedYear : 'Tahun'}',
                monthlyStatusCounts,
                hasData,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Widget buat bar chart
  Widget _buildChartSection(String title, Map<String, int> statusCounts, bool hasData) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: Color(0xFF4CAF50),
          ),
        ),
        SizedBox(height: 16),
        Container(
          height: 250,
          decoration: BoxDecoration(
            border: Border.all(color: Colors.grey.shade300),
            borderRadius: BorderRadius.circular(12),
          ),
          child: hasData
              ? Padding(
                  padding: EdgeInsets.all(16),
                  child: BarChart(
                    BarChartData(
                      titlesData: FlTitlesData(
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            getTitlesWidget: (value, meta) {
                              switch (value.toInt()) {
                                case 0: return Text('Close', style: TextStyle(fontSize: 12));
                                case 1: return Text('Reschedule', style: TextStyle(fontSize: 10));
                                case 2: return Text('Inprogress', style: TextStyle(fontSize: 10));
                                case 3: return Text('WMatt', style: TextStyle(fontSize: 12));
                                case 4: return Text('WShutt', style: TextStyle(fontSize: 12));
                                case 5: return Text('Pilih Status', style: TextStyle(fontSize: 10));
                                default: return Text('');
                              }
                            },
                          ),
                        ),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 40,
                          ),
                        ),
                        topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      ),
                      borderData: FlBorderData(show: true),
                      barGroups: _generateBarChartData(statusCounts),
                      maxY: statusCounts.values.isEmpty ? 5 : statusCounts.values.reduce((a, b) => a > b ? a : b).toDouble() + 2,
                    ),
                  ),
                )
              : Center(
                  child: Text(
                    'Tidak ada data untuk ditampilkan',
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                ),
        ),
      ],
    );
  }

  // Widget buat pie chart
  Widget _buildPieChartSection(String title, Map<String, int> statusCounts, bool hasData) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: Color(0xFF4CAF50),
          ),
        ),
        SizedBox(height: 16),
        Container(
          height: 250,
          decoration: BoxDecoration(
            border: Border.all(color: Colors.grey.shade300),
            borderRadius: BorderRadius.circular(12),
          ),
          child: hasData
              ? Padding(
                  padding: EdgeInsets.all(16),
                  child: PieChart(
                    PieChartData(
                      sections: _generatePieChartData(statusCounts),
                      centerSpaceRadius: 40,
                      sectionsSpace: 2,
                    ),
                  ),
                )
              : Center(
                  child: Text(
                    'Tidak ada data untuk ditampilkan',
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                ),
        ),
      ],
    );
  }

  // Widget buat tabel data
  Widget _buildTableSection(String title, List<Map<String, dynamic>> data) {
    // Pastikan bulan & tahun valid
    String displayMonth = selectedMonth.isNotEmpty ? selectedMonth : 'Bulan';
    String displayYear = selectedYear.isNotEmpty ? selectedYear : 'Tahun';
    
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$title - $displayMonth $displayYear',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: Color(0xFF4CAF50),
          ),
        ),
        SizedBox(height: 10),
        if (data.isNotEmpty)
          _buildDataTable(data)
        else
          Container(
            padding: EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.grey.shade100,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'Tidak ada data $title untuk periode ini',
              style: TextStyle(color: Colors.grey.shade600),
            ),
          ),
      ],
    );
  }

  // Widget buat isi tabel
  Widget _buildDataTable(List<Map<String, dynamic>> data) {
    if (data.isEmpty) {
      return Text('Tidak ada data untuk ditampilkan');
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowColor: WidgetStateProperty.all(Color(0xFFE8F5E9)),
        columnSpacing: 16,
        columns: [
          DataColumn(
            label: Text('Tanggal', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          DataColumn(
            label: Text('Work Order', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          DataColumn(
            label: Text('Jenis WO', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          DataColumn(
            label: Text('Deskripsi', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          DataColumn(
            label: Text('Status', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
        rows: data.map((item) {
          Color statusColor = _getStatusColor(item['status']?.toString() ?? '');
          String dateStr = item['tanggal']?.toString() ?? item['timestamp']?.toString() ?? '';
          
          // Format date biar enak dibaca
          String displayDate = '';
          if (dateStr.isNotEmpty) {
            try {
              DateTime date = DateTime.parse(dateStr);
              displayDate = '${date.day}/${date.month}/${date.year}';
            } catch (e) {
              displayDate = dateStr;
            }
          }

          return DataRow(
            cells: [
              DataCell(Text(displayDate)),
              DataCell(Text(item['wo']?.toString() ?? '-')),
              DataCell(Text(item['jenis_wo']?.toString() ?? '-')),
              DataCell(
                SizedBox(
                  width: 200,
                  child: Text(
                    item['desc']?.toString() ?? '-',
                    overflow: TextOverflow.ellipsis,
                    maxLines: 2,
                  ),
                ),
              ),
              DataCell(
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: statusColor.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: statusColor.withOpacity(0.3)),
                  ),
                  child: Text(
                    item['status']?.toString() ?? 'N/A',
                    style: TextStyle(
                      color: statusColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
            ],
          );
        }).toList(),
      ),
    );
  }

  // Biar status ada warnanya
  Color _getStatusColor(String status) {
    switch (status) {
      case 'Close':
        return Colors.green;
      case 'Inprogress':
        return Colors.orange;
      case 'Reschedule':
        return Colors.red;
      case 'WMatt':
        return Colors.amber[700]!;
      case 'WShutt':
        return Colors.blue;
      case 'Pilih Status':
        return Colors.grey;
      default:
        return Colors.grey;
    }
  }
}
// Selesai, tinggal dipakai buat rekap dan analisis data WO