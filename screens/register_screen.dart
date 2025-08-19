import 'package:flutter/material.dart';

class RegisterScreen extends StatelessWidget {
  const RegisterScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[50],
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.copyright, size: 48, color: Colors.green.shade700),
              SizedBox(height: 16),
              Text(
                'Aplikasi ini khusus untuk anggota Bidang Kontrol dan Instrumen PLTU Pacitan',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.green.shade900),
              ),
              SizedBox(height: 16),
              Text(
                'Untuk keamanan informasi, silahkan hubungi Admin yang bertugas untuk pembuatan akun Anda!\n\nHave a Nice Day!\n',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, color: Colors.grey[700]),
              ),
              SizedBox(height: 24),
              Text(
                'Developer',
                style: TextStyle(fontSize: 14, color: Colors.grey[500], fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
      ),
    );
  }
}