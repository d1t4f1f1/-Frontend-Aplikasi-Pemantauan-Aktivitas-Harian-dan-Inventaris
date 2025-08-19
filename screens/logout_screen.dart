// Halaman Logout - Buat keluar dari aplikasi dan kembali ke login
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart'; // Jika menggunakan Firebase Authentication
import 'login_screen.dart'; // Import halaman login
import '../services/auth_service.dart'; // Import AuthService

class LogoutPage extends StatelessWidget {
  const LogoutPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Logout')),
      body: Center(
        child: ElevatedButton(
          onPressed: () async {
            // Konfirmasi sebelum logout
            final confirm = await showDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: Text('Konfirmasi Logout'),
                content: Text('Apakah Anda yakin ingin logout?'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text('Batal'),
                  ),
                  ElevatedButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: Text('Ya'),
                  ),
                ],
              ),
            );
            if (confirm == true) {
              // Proses logout
              final user = FirebaseAuth.instance.currentUser;
              if (user != null) {
                await AuthService().setUserOffline(user.uid); // Set status offline
              }
              await FirebaseAuth.instance.signOut(); // Logout dari Firebase

              // Redirect ke halaman login
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(builder: (context) => LoginScreen()),
              );
            }
          },
          child: Text('Logout'),
        ),
      ),
    );
  }
}
// Selesai, tinggal dipakai buat keluar aplikasi
