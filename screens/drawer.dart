// Drawer ini buat navigasi ke semua halaman utama aplikasi
import 'package:monikin/screens/history_screen.dart'; // Halaman riwayat
import 'package:monikin/screens/logout_screen.dart'; // Halaman logout
import 'package:monikin/screens/pengambilan_screen.dart'; // Halaman pengambilan barang
import 'package:monikin/screens/permintaan_screen.dart'; // Halaman permintaan barang
import 'package:monikin/screens/persediaan_screen.dart'; // Halaman persediaan barang
import 'package:monikin/screens/profilanggota_screen.dart'; // Halaman profil anggota
import 'package:monikin/screens/ubahpassword_screen.dart'; // Halaman ubah password
import 'package:flutter/material.dart';
import 'package:monikin/screens/home_screen.dart'; // Halaman utama
import 'package:monikin/screens/task_management_screen.dart'; // Halaman manajemen tugas
import 'nontactical_screen.dart'; // Halaman WO non-taktikal
import '../models/user_model.dart'; // Model user
import '../services/auth_service.dart'; // Service auth
import '../widgets/role_based_widget.dart'; // Widget khusus role

// Widget drawer utama
class AppDrawer extends StatefulWidget {
  const AppDrawer({super.key});

  @override
  State<AppDrawer> createState() => _AppDrawerState();
}

class _AppDrawerState extends State<AppDrawer> {
  final AuthService _authService = AuthService(); // Buat ambil data user
  UserModel? currentUser;

  @override
  void initState() {
    super.initState();
    _loadCurrentUser(); // Pas drawer dibuka, ambil data user dulu
  }

  // Fungsi buat ambil data user yang lagi login
  Future<void> _loadCurrentUser() async {
    currentUser = await _authService.getCurrentUserData();
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return Drawer(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          // Header drawer, isinya avatar, username, dan role
          DrawerHeader(
            decoration: BoxDecoration(color: Colors.green.shade700),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 30,
                  backgroundColor: Colors.white,
                  child: Icon(
                    Icons.person,
                    size: 40,
                    color: Colors.green.shade700,
                  ),
                ),
                SizedBox(height: 10),
                Text(
                  currentUser?.username ?? 'Loading...',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  currentUser?.role.toUpperCase() ?? '',
                  style: TextStyle(color: Colors.white70, fontSize: 14),
                ),
              ],
            ),
          ),

          // Menu Tactical WO (Work Order Taktikal), kecuali gudang
          if (currentUser?.role.toLowerCase() != 'gudang')
            RoleBasedWidget(
              user: currentUser,
              adminWidget: ListTile(
                leading: Icon(Icons.engineering, color: Colors.green.shade700),
                title: Text('Tactical WO'),
                onTap: () {
                  Navigator.pop(context);
                  Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(builder: (context) => TacticalWOPage()),
                  );
                },
              ),
              supervisorWidget: ListTile(
                leading: Icon(Icons.engineering, color: Colors.green.shade700),
                title: Text('Tactical WO'),
                onTap: () {
                  Navigator.pop(context);
                  Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(builder: (context) => TacticalWOPage()),
                  );
                },
              ),
              karyawanWidget: ListTile(
                leading: Icon(Icons.engineering, color: Colors.green.shade700),
                title: Text('Tactical WO'),
                onTap: () {
                  Navigator.pop(context);
                  Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(builder: (context) => TacticalWOPage()),
                  );
                },
              ),
            ),

          // Menu Non-Tactical WO, kecuali gudang
          if (currentUser?.role.toLowerCase() != 'gudang')
            RoleBasedWidget(
              user: currentUser,
              adminWidget: ListTile(
                leading: Icon(Icons.work_outline, color: Colors.green.shade700),
                title: Text('Non-Tactical WO'),
                onTap: () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (context) => NonTacticalWOPage()),
                  );
                },
              ),
              supervisorWidget: ListTile(
                leading: Icon(Icons.work_outline, color: Colors.green.shade700),
                title: Text('Non-Tactical WO'),
                onTap: () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (context) => NonTacticalWOPage()),
                  );
                },
              ),
              karyawanWidget: ListTile(
                leading: Icon(Icons.work_outline, color: Colors.green.shade700),
                title: Text('Non-Tactical WO'),
                onTap: () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (context) => NonTacticalWOPage()),
                  );
                },
              ),
            ),

          // Menu Task Management, cuma admin & supervisor
          if (currentUser?.role.toLowerCase() == 'admin' || currentUser?.role.toLowerCase() == 'supervisor')
            ListTile(
              leading: Icon(Icons.assignment, color: Colors.green.shade700),
              title: Text('Task Management'),
              onTap: () {
                Navigator.pop(context);
                Navigator.pushReplacement(
                  context,
                  MaterialPageRoute(builder: (context) => TaskManagementScreen()),
                );
              },
            ),

          Divider(), // Garis pemisah

          // Menu Persediaan Barang
          ListTile(
            leading: Icon(Icons.warehouse, color: Colors.blue.shade700),
            title: Text('Persediaan Barang'),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => PersediaanPage()),
              );
            },
          ),
          // Menu Pengambilan Barang
          ListTile(
            leading: Icon(Icons.inventory, color: Colors.blue.shade700),
            title: Text('Pengambilan Barang'),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => PengambilanPage()),
              );
            },
          ),
          // Menu Permintaan Barang
          ListTile(
            leading: Icon(Icons.request_page, color: Colors.blue.shade700),
            title: Text('Permintaan Barang'),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => PermintaanPage()),
              );
            },
          ),

          Divider(), // Garis pemisah

          // Menu History, kecuali gudang
          if (currentUser?.role.toLowerCase() != 'gudang')
            ListTile(
              leading: Icon(Icons.history, color: Colors.orange.shade700),
              title: Text('History'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => HistoryPage()),
                );
              },
            ),

          // Menu pengaturan anggota, khusus admin & supervisor
          RoleBasedWidget(
            user: currentUser,
            adminWidget: Column(
              children: [
                Divider(),
                ListTile(
                  leading: Icon(
                    Icons.admin_panel_settings,
                    color: Colors.red.shade700,
                  ),
                  title: Text('Pengaturan Anggota'),
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => AturProfilAnggotaPage(),
                      ),
                    );
                  },
                ),
              ],
            ),
            supervisorWidget: Column(
              children: [
                Divider(),
                ListTile(
                  leading: Icon(
                    Icons.supervisor_account,
                    color: Colors.purple.shade700,
                  ),
                  title: Text('Pengaturan Anggota'),
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => AturProfilAnggotaPage(),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),

          Divider(), // Garis pemisah

          // Menu Lokasi Karyawan (GPS), sekarang bisa diakses semua role
          ListTile(
            leading: Icon(Icons.location_on, color: Colors.teal),
            title: Text('Lokasi Karyawan'),
            onTap: () {
              Navigator.pop(context);
              Navigator.pushNamed(context, '/gps');
            },
          ),

          // Menu ubah password
          ListTile(
            leading: Icon(Icons.lock, color: Colors.grey.shade700),
            title: Text('Atur Password'),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => UbahPasswordPage()),
              );
            },
          ),

          // Menu logout
          ListTile(
            leading: Icon(Icons.logout, color: Colors.red.shade700),
            title: Text('Logout'),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => LogoutPage()),
              );
            },
          ),
        ],
      ),
    );
  }
}
// Drawer selesai, tinggal dipakai di semua halaman utama
