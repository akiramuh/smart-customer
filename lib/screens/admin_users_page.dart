import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Panduan pengelolaan akun untuk proyek yang tetap menggunakan Firebase Spark.
///
/// Akun dibuat dan dikelola melalui Firebase Console. Aplikasi klien tidak
/// diberi hak untuk membuat akun atau mengubah dokumen role pengguna.
class AdminUsersPage extends StatelessWidget {
  const AdminUsersPage({super.key});

  String? _currentUid() {
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  Future<void> _copyUid(BuildContext context, String uid) async {
    await Clipboard.setData(ClipboardData(text: uid));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('UID berhasil disalin.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final uid = _currentUid();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Panduan Pengguna'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.lock_outline_rounded,
                        color: colors.onPrimaryContainer),
                    const SizedBox(width: 9),
                    Text(
                      'Firebase Spark',
                      style: TextStyle(
                        color: colors.onPrimaryContainer,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'Pengelolaan akun dilakukan melalui Firebase Console. '
                  'Smart Customer tidak memanggil Cloud Functions dan tidak '
                  'memerlukan upgrade ke Blaze.',
                  style: TextStyle(
                    color: colors.onPrimaryContainer,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          _GuideSection(
            number: '1',
            title: 'Buat akun pengguna',
            children: [
              const Text(
                'Buka Firebase Console untuk proyek smart-customer-ecc66, '
                'kemudian pilih Authentication → Users → Add user. '
                'Masukkan email dan kata sandi pengguna.',
              ),
              const SizedBox(height: 8),
              const _ConsolePath(
                value:
                    'https://console.firebase.google.com/project/smart-customer-ecc66/authentication/users',
              ),
            ],
          ),
          const SizedBox(height: 16),
          _GuideSection(
            number: '2',
            title: 'Atur role di Firestore',
            children: [
              const Text(
                'Salin UID dari akun Authentication. Di Cloud Firestore, '
                'buat atau buka collection users lalu buat dokumen dengan '
                'Document ID yang sama persis dengan UID tersebut.',
              ),
              if (uid != null) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => _copyUid(context, uid),
                  icon: const Icon(Icons.copy_rounded),
                  label: const Text('Salin UID akun yang sedang login'),
                ),
              ],
              const SizedBox(height: 12),
              const Text('Isi dokumen dengan field berikut:'),
              const SizedBox(height: 8),
              const _CodePanel(
                code: '{\n  "role": "viewer",\n  "disabled": false\n}',
              ),
              const SizedBox(height: 8),
              const Text(
                'Ganti viewer sesuai hak akses yang dibutuhkan. '
                'Nama dokumen wajib menggunakan UID dari Firebase Authentication.',
              ),
            ],
          ),
          const SizedBox(height: 16),
          _GuideSection(
            number: '3',
            title: 'Pilih hak akses',
            children: const [
              _RoleDescription(
                role: 'admin',
                description:
                    'Mengakses seluruh dashboard, pengaturan, log aktivitas, '
                    'dan panduan pengguna.',
              ),
              SizedBox(height: 10),
              _RoleDescription(
                role: 'operator',
                description:
                    'Melihat data dan menjalankan pengaturan operasional '
                    'serta kontrol kamera.',
              ),
              SizedBox(height: 10),
              _RoleDescription(
                role: 'viewer',
                description:
                    'Hanya melihat dashboard, analitik, dan riwayat.',
              ),
            ],
          ),
          const SizedBox(height: 16),
          _GuideSection(
            number: '4',
            title: 'Nonaktifkan atau aktifkan akun',
            children: const [
              Text(
                'Pada Authentication → Users, pilih akun lalu ubah status '
                'Disable/Enable. Setelah itu, buka dokumen users/{UID} di '
                'Firestore dan sesuaikan field disabled menjadi true '
                'atau false. Kedua status harus konsisten.',
              ),
              SizedBox(height: 8),
              _CodePanel(code: '"disabled": true'),
            ],
          ),
          const SizedBox(height: 16),
          _GuideSection(
            number: '5',
            title: 'Hapus akun',
            children: const [
              Text(
                'Hapus akun dari Firebase Authentication, kemudian hapus '
                'dokumen users/{UID} yang bersangkutan di Firestore. '
                'Jangan menghapus dokumen role saja karena akun Authentication '
                'masih dapat mencoba login.',
              ),
            ],
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.shield_outlined, color: colors.onSurfaceVariant),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Keamanan: Firestore Rules menolak perubahan role dari '
                    'aplikasi klien. Lakukan perubahan hanya melalui Firebase '
                    'Console dengan akun administrator proyek yang tepercaya.',
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 12,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GuideSection extends StatelessWidget {
  const _GuideSection({
    required this.number,
    required this.title,
    required this.children,
  });

  final String number;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 15,
                backgroundColor: colors.primaryContainer,
                child: Text(
                  number,
                  style: TextStyle(
                    color: colors.onPrimaryContainer,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }
}

class _RoleDescription extends StatelessWidget {
  const _RoleDescription({
    required this.role,
    required this.description,
  });

  final String role;
  final String description;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 76,
          child: Text(
            role,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        Expanded(child: Text(description)),
      ],
    );
  }
}

class _CodePanel extends StatelessWidget {
  const _CodePanel({required this.code});

  final String code;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: SelectableText(
        code,
        style: const TextStyle(
          fontFamily: 'monospace',
          fontSize: 12,
          height: 1.5,
        ),
      ),
    );
  }
}

class _ConsolePath extends StatelessWidget {
  const _ConsolePath({required this.value});

  final String value;

  @override
  Widget build(BuildContext context) {
    return SelectableText(
      value,
      style: TextStyle(
        color: Theme.of(context).colorScheme.primary,
        fontSize: 12,
        decoration: TextDecoration.underline,
      ),
    );
  }
}
