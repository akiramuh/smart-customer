import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/admin_user_service.dart';

class UsersPage extends StatefulWidget {
  const UsersPage({super.key, this.userService});

  final AdminUserService? userService;

  @override
  State<UsersPage> createState() => _UsersPageState();
}

class _UsersPageState extends State<UsersPage> {
  late final AdminUserService _service =
      widget.userService ?? AdminUserService();
  late Future<bool> _adminFuture = _checkAdmin();
  Future<List<ManagedUser>>? _usersFuture;
  bool _busy = false;

  Future<bool> _checkAdmin() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return false;
    final snapshot = await FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .get();
    final isAdmin = snapshot.data()?['role'] == 'admin';
    if (isAdmin) _usersFuture = _service.listUsers();
    return isAdmin;
  }

  void _reload() {
    setState(() {
      _usersFuture = null;
      _adminFuture = _checkAdmin();
    });
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _addUser() async {
    final data = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => const _UserEditorDialog(),
    );
    if (data == null || !mounted) return;

    setState(() => _busy = true);
    try {
      await _service.createUser(
        email: data['email'] as String,
        displayName: data['displayName'] as String,
        password: data['password'] as String,
        role: data['role'] as String,
      );
      if (!mounted) return;
      _showMessage('Akun berhasil dibuat.');
      _reload();
    } on FirebaseFunctionsException catch (error) {
      if (mounted) _showMessage(error.message ?? error.code);
    } catch (error) {
      if (mounted) _showMessage('Gagal membuat akun: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editUser(ManagedUser user) async {
    final data = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _UserEditorDialog(user: user),
    );
    if (data == null || !mounted) return;

    setState(() => _busy = true);
    try {
      await _service.updateUser(
        uid: user.uid,
        email: data['email'] as String,
        displayName: data['displayName'] as String,
        role: data['role'] as String,
      );
      if (!mounted) return;
      _showMessage('Data pengguna berhasil diperbarui.');
      _reload();
    } on FirebaseFunctionsException catch (error) {
      if (mounted) _showMessage(error.message ?? error.code);
    } catch (error) {
      if (mounted) _showMessage('Gagal memperbarui pengguna: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleDisabled(ManagedUser user) async {
    final disable = !user.disabled;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(disable ? 'Nonaktifkan akun?' : 'Aktifkan akun kembali?'),
        content: Text(
          disable
              ? 'Pengguna ' + user.email + ' tidak akan dapat login sampai akun diaktifkan kembali.'
              : 'Pengguna ' + user.email + ' akan dapat login kembali.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(disable ? 'Nonaktifkan' : 'Aktifkan'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await _service.setDisabled(uid: user.uid, disabled: disable);
      if (!mounted) return;
      _showMessage(disable ? 'Akun dinonaktifkan.' : 'Akun diaktifkan kembali.');
      _reload();
    } on FirebaseFunctionsException catch (error) {
      if (mounted) _showMessage(error.message ?? error.code);
    } catch (error) {
      if (mounted) _showMessage('Gagal mengubah status akun: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteUser(ManagedUser user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hapus akun pengguna?'),
        content: Text(
          'Akun ' + user.email + ' akan dihapus permanen dari Firebase Authentication dan data role-nya di Firestore.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFB42318),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Hapus permanen'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await _service.deleteUser(user.uid);
      if (!mounted) return;
      _showMessage('Akun berhasil dihapus.');
      _reload();
    } on FirebaseFunctionsException catch (error) {
      if (mounted) _showMessage(error.message ?? error.code);
    } catch (error) {
      if (mounted) _showMessage('Gagal menghapus akun: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _roleLabel(String role) {
    switch (role) {
      case 'admin':
        return 'Admin';
      case 'operator':
        return 'Operator';
      case 'viewer':
        return 'Viewer';
      default:
        return 'Belum diatur';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Manajemen Pengguna'),
        backgroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Muat ulang',
            onPressed: _busy ? null : _reload,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: FutureBuilder<bool>(
        future: _adminFuture,
        builder: (context, adminSnapshot) {
          if (adminSnapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (adminSnapshot.hasError || adminSnapshot.data != true) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.admin_panel_settings_outlined, size: 48),
                    SizedBox(height: 12),
                    Text(
                      'Halaman khusus administrator',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'Akun dengan role admin diperlukan untuk mengelola pengguna. Semua perubahan tetap diverifikasi di server.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            );
          }

          final usersFuture = _usersFuture;
          if (usersFuture == null) {
            return const Center(child: CircularProgressIndicator());
          }

          return FutureBuilder<List<ManagedUser>>(
            future: usersFuture,
            builder: (context, usersSnapshot) {
              if (usersSnapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (usersSnapshot.hasError) {
                final error = usersSnapshot.error;
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.cloud_off_outlined, size: 42),
                        const SizedBox(height: 12),
                        const Text(
                          'Daftar pengguna tidak dapat dimuat.',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 6),
                        Text(error.toString(), textAlign: TextAlign.center),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: _reload,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Coba lagi'),
                        ),
                      ],
                    ),
                  ),
                );
              }

              final users = usersSnapshot.data ?? const <ManagedUser>[];
              final currentUid = FirebaseAuth.instance.currentUser?.uid;
              return Stack(
                children: [
                  Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 20, 24, 14),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Pengguna Sistem',
                                    style: TextStyle(
                                      fontSize: 25,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF152033),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    users.length.toString() + ' akun terdaftar · Admin, Operator, Viewer',
                                    style: const TextStyle(color: Color(0xFF667085)),
                                  ),
                                ],
                              ),
                            ),
                            FilledButton.icon(
                              onPressed: _busy ? null : _addUser,
                              icon: const Icon(Icons.person_add_alt_1),
                              label: const Text('Tambah pengguna'),
                            ),
                          ],
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 24),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Hak akses akun diubah melalui endpoint server yang memvalidasi administrator.',
                            style: TextStyle(fontSize: 12, color: Color(0xFF667085)),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Expanded(
                        child: users.isEmpty
                            ? const Center(child: Text('Belum ada akun pengguna.'))
                            : ListView.separated(
                                padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
                                itemCount: users.length,
                                separatorBuilder: (_, __) => const SizedBox(height: 8),
                                itemBuilder: (context, index) {
                                  final user = users[index];
                                  final isSelf = user.uid == currentUid;
                                  return Card(
                                    child: ListTile(
                                      contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 6,
                                      ),
                                      leading: CircleAvatar(
                                        backgroundColor: user.disabled
                                            ? const Color(0xFFF2F4F7)
                                            : const Color(0xFFEAF2FF),
                                        child: Icon(
                                          Icons.person_outline_rounded,
                                          color: user.disabled
                                              ? const Color(0xFF98A2B3)
                                              : const Color(0xFF175CD3),
                                        ),
                                      ),
                                      title: Text(
                                        user.displayName.isEmpty
                                            ? user.email
                                            : user.displayName,
                                        style: const TextStyle(fontWeight: FontWeight.w700),
                                      ),
                                      subtitle: Text(
                                        user.email +
                                            ' · ' +
                                            _roleLabel(user.role) +
                                            (isSelf ? ' · Anda' : ''),
                                      ),
                                      trailing: Wrap(
                                        spacing: 6,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          Chip(
                                            label: Text(
                                              user.disabled ? 'Nonaktif' : 'Aktif',
                                              style: const TextStyle(fontSize: 11),
                                            ),
                                            visualDensity: VisualDensity.compact,
                                            backgroundColor: user.disabled
                                                ? const Color(0xFFF2F4F7)
                                                : const Color(0xFFECFDF3),
                                            side: BorderSide.none,
                                          ),
                                          PopupMenuButton<String>(
                                            enabled: !_busy,
                                            tooltip: 'Aksi pengguna',
                                            onSelected: (action) {
                                              if (action == 'edit') _editUser(user);
                                              if (action == 'toggle') _toggleDisabled(user);
                                              if (action == 'delete') _deleteUser(user);
                                            },
                                            itemBuilder: (_) => [
                                              const PopupMenuItem(
                                                value: 'edit',
                                                child: ListTile(
                                                  dense: true,
                                                  leading: Icon(Icons.edit_outlined),
                                                  title: Text('Ubah data dan role'),
                                                ),
                                              ),
                                              PopupMenuItem(
                                                value: 'toggle',
                                                enabled: !isSelf,
                                                child: ListTile(
                                                  dense: true,
                                                  leading: Icon(
                                                    user.disabled
                                                        ? Icons.check_circle_outline
                                                        : Icons.block_outlined,
                                                  ),
                                                  title: Text(
                                                    user.disabled ? 'Aktifkan akun' : 'Nonaktifkan akun',
                                                  ),
                                                ),
                                              ),
                                              PopupMenuItem(
                                                value: 'delete',
                                                enabled: !isSelf,
                                                child: const ListTile(
                                                  dense: true,
                                                  leading: Icon(Icons.delete_outline, color: Color(0xFFB42318)),
                                                  title: Text('Hapus akun'),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                  if (_busy)
                    Positioned.fill(
                      child: ColoredBox(
                        color: Colors.black12,
                        child: const Center(child: CircularProgressIndicator()),
                      ),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _UserEditorDialog extends StatefulWidget {
  const _UserEditorDialog({this.user});

  final ManagedUser? user;

  @override
  State<_UserEditorDialog> createState() => _UserEditorDialogState();
}

class _UserEditorDialogState extends State<_UserEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _emailController;
  final _passwordController = TextEditingController();
  late String _role;
  bool _obscurePassword = true;

  bool get _isEditing => widget.user != null;
  bool get _isSelf =>
      widget.user?.uid == FirebaseAuth.instance.currentUser?.uid;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.user?.displayName ?? '');
    _emailController = TextEditingController(text: widget.user?.email ?? '');
    const roles = {'admin', 'operator', 'viewer'};
    _role = roles.contains(widget.user?.role) ? widget.user!.role : 'viewer';
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'Bagian ini wajib diisi.' : null;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_isEditing ? 'Ubah pengguna' : 'Tambah pengguna'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _nameController,
                  decoration: const InputDecoration(
                    labelText: 'Nama pengguna',
                    border: OutlineInputBorder(),
                  ),
                  validator: _required,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    if (_required(value) != null) return _required(value);
                    if (!value!.contains('@') || !value.contains('.')) {
                      return 'Format email tidak valid.';
                    }
                    return null;
                  },
                ),
                if (!_isEditing) ...[
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _passwordController,
                    obscureText: _obscurePassword,
                    decoration: InputDecoration(
                      labelText: 'Password awal (min. 8 karakter)',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                        icon: Icon(
                          _obscurePassword ? Icons.visibility : Icons.visibility_off,
                        ),
                      ),
                    ),
                    validator: (value) {
                      if (value == null || value.length < 8) {
                        return 'Password minimal 8 karakter.';
                      }
                      return null;
                    },
                  ),
                ],
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: _role,
                  decoration: const InputDecoration(
                    labelText: 'Role akses',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'admin', child: Text('Admin · Kelola seluruh sistem')),
                    DropdownMenuItem(value: 'operator', child: Text('Operator · Operasional')),
                    DropdownMenuItem(value: 'viewer', child: Text('Viewer · Hanya melihat')),
                  ],
                  onChanged: _isSelf
                      ? null
                      : (value) {
                          if (value != null) setState(() => _role = value);
                        },
                ),
                if (_isSelf)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Role akun yang sedang digunakan tidak dapat diubah dari sesi ini.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF667085)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.pop(context, <String, dynamic>{
              'displayName': _nameController.text.trim(),
              'email': _emailController.text.trim(),
              'password': _passwordController.text,
              'role': _role,
            });
          },
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}
