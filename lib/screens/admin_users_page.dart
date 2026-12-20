import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../models/admin_user.dart';
import '../services/admin_user_service.dart';

class AdminUsersPage extends StatefulWidget {
  const AdminUsersPage({super.key});

  @override
  State<AdminUsersPage> createState() => _AdminUsersPageState();
}

class _AdminUsersPageState extends State<AdminUsersPage> {
  final AdminUserService _service = AdminUserService();
  final TextEditingController _searchController = TextEditingController();

  List<AdminUser> _users = const [];
  String? _nextPageToken;
  String? _error;
  String _search = '';
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasLoaded = false;
  bool _initialLoadScheduled = false;
  bool _working = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _scheduleInitialLoad() {
    if (_initialLoadScheduled || _hasLoaded) return;
    _initialLoadScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _hasLoaded) return;
      _loadUsers(reset: true);
    });
  }

  Future<void> _loadUsers({required bool reset}) async {
    if (_loading || _loadingMore) return;
    setState(() {
      _error = null;
      if (reset) {
        _loading = true;
        _nextPageToken = null;
      } else {
        _loadingMore = true;
      }
    });

    try {
      final page = await _service.listUsers(
        pageToken: reset ? null : _nextPageToken,
      );
      if (!mounted) return;
      setState(() {
        _users = reset ? page.users : [..._users, ...page.users];
        _nextPageToken = page.nextPageToken;
        _hasLoaded = true;
        _loading = false;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _friendlyError(error);
        _hasLoaded = true;
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  String _friendlyError(Object error) {
    if (error is FirebaseFunctionsException) {
      switch (error.code) {
        case 'not-found':
          return 'Cloud Function manageUsers belum tersedia. Deploy Cloud '
              'Functions ke project Firebase sebelum menggunakan fitur ini.';
        case 'permission-denied':
          return 'Akses ditolak. Fitur ini hanya untuk administrator aktif.';
        case 'unauthenticated':
          return 'Sesi login tidak tersedia. Silakan login kembali.';
        case 'already-exists':
          return 'Email tersebut sudah digunakan oleh akun lain.';
        case 'invalid-argument':
        case 'failed-precondition':
          return error.message ?? 'Permintaan tidak dapat diproses.';
        case 'unavailable':
        case 'deadline-exceeded':
          return 'Layanan Firebase sedang tidak tersedia. Coba lagi.';
      }
    }
    return 'Terjadi kesalahan saat mengelola akun. Periksa koneksi lalu coba lagi.';
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _runAction({
    required String successMessage,
    required Future<void> Function() action,
  }) async {
    if (_working) return;
    setState(() => _working = true);
    try {
      await action();
      if (!mounted) return;
      _showSnack(successMessage);
    } catch (error) {
      _showSnack(_friendlyError(error));
    } finally {
      if (mounted) {
        setState(() => _working = false);
        await _loadUsers(reset: true);
      }
    }
  }

  Future<void> _openUserForm({AdminUser? user}) async {
    final formKey = GlobalKey<FormState>();
    final emailController = TextEditingController(text: user?.email ?? '');
    final nameController = TextEditingController(text: user?.displayName ?? '');
    final passwordController = TextEditingController();
    final isEditing = user != null;
    final isSelf = user?.uid == FirebaseAuth.instance.currentUser?.uid;
    const roles = ['admin', 'operator', 'viewer'];
    String? selectedRole = roles.contains(user?.role)
        ? user!.role
        : (isEditing ? null : 'viewer');

    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(isEditing ? 'Ubah pengguna' : 'Buat akun pengguna'),
          content: SizedBox(
            width: 420,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      controller: emailController,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'Email',
                        prefixIcon: Icon(Icons.email_outlined),
                      ),
                      validator: (value) {
                        final email = value?.trim() ?? '';
                        if (email.isEmpty ||
                            !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                .hasMatch(email)) {
                          return 'Masukkan email yang valid.';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: nameController,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Nama tampilan (opsional)',
                        prefixIcon: Icon(Icons.person_outline_rounded),
                      ),
                    ),
                    if (!isEditing) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: passwordController,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'Password awal',
                          helperText: 'Minimal 8 karakter.',
                          prefixIcon: Icon(Icons.lock_outline_rounded),
                        ),
                        validator: (value) {
                          if ((value ?? '').length < 8) {
                            return 'Password minimal 8 karakter.';
                          }
                          return null;
                        },
                      ),
                    ],
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: selectedRole,
                      decoration: InputDecoration(
                        labelText: 'Role akses',
                        helperText: isEditing && selectedRole == null
                            ? 'Role lama tidak dikenal. Pilih hanya bila ingin '
                                'mengubah role akun.'
                            : null,
                        prefixIcon: const Icon(
                          Icons.admin_panel_settings_outlined,
                        ),
                      ),
                      hint: const Text('Belum diatur'),
                      items: roles
                          .map(
                            (role) => DropdownMenuItem(
                              value: role,
                              child: Text(AdminUser.roleLabel(role)),
                            ),
                          )
                          .toList(),
                      validator: (value) {
                        if (!isEditing && value == null) {
                          return 'Pilih role untuk akun baru.';
                        }
                        return null;
                      },
                      onChanged: isSelf
                          ? null
                          : (value) {
                              setDialogState(() => selectedRole = value);
                            },
                    ),
                    if (isSelf) ...[
                      const SizedBox(height: 8),
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Role akun administrator yang sedang digunakan '
                          'tidak dapat diturunkan dari sesi ini.',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () {
                if (!formKey.currentState!.validate()) return;
                final values = <String, String>{
                  'email': emailController.text.trim(),
                  'displayName': nameController.text.trim(),
                  'password': passwordController.text,
                };
                if (selectedRole != null) {
                  values['role'] = selectedRole!;
                }
                Navigator.of(dialogContext).pop(values);
              },
              child: Text(isEditing ? 'Simpan' : 'Buat akun'),
            ),
          ],
        ),
      ),
    );

    emailController.dispose();
    nameController.dispose();
    passwordController.dispose();
    if (values == null || !mounted) return;

    if (user != null) {
      await _runAction(
        successMessage: 'Data pengguna berhasil diperbarui.',
        action: () => _service.updateUser(
          uid: user.uid,
          email: values['email'],
          displayName: values['displayName'],
          role: values['role'],
        ),
      );
    } else {
      await _runAction(
        successMessage: 'Akun pengguna berhasil dibuat.',
        action: () => _service.createUser(
          email: values['email']!,
          password: values['password']!,
          displayName: values['displayName'],
          role: values['role']!,
        ),
      );
    }
  }

  Future<void> _toggleDisabled(AdminUser user) async {
    final disable = !user.disabled;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(disable ? 'Nonaktifkan akun?' : 'Aktifkan akun?'),
        content: Text(
          disable
              ? 'Pengguna ${user.email} tidak akan dapat login sampai akun '
                  'diaktifkan kembali.'
              : 'Pengguna ${user.email} dapat login kembali setelah akun '
                  'diaktifkan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(disable ? 'Nonaktifkan' : 'Aktifkan'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    await _runAction(
      successMessage: disable
          ? 'Akun berhasil dinonaktifkan.'
          : 'Akun berhasil diaktifkan.',
      action: () => _service.setDisabled(
        uid: user.uid,
        disabled: disable,
      ),
    );
  }

  Future<void> _deleteUser(AdminUser user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hapus akun pengguna?'),
        content: Text(
          'Akun ${user.email} akan dihapus dari Firebase Authentication dan '
          'dokumen rolenya juga dihapus. Tindakan ini tidak dapat dibatalkan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    await _runAction(
      successMessage: 'Akun pengguna berhasil dihapus.',
      action: () => _service.deleteUser(user.uid),
    );
  }

  String _formatDate(DateTime? value) {
    if (value == null) return 'Belum pernah login';
    final local = value.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$day/$month/${local.year} $hour:$minute';
  }

  List<AdminUser> get _visibleUsers {
    final query = _search.trim().toLowerCase();
    if (query.isEmpty) return _users;
    return _users.where((user) {
      return user.email.toLowerCase().contains(query) ||
          user.displayName.toLowerCase().contains(query) ||
          AdminUser.roleLabel(user.role).toLowerCase().contains(query);
    }).toList(growable: false);
  }

  Widget _buildAccessGate(
    BuildContext context,
    AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> snapshot,
  ) {
    if (snapshot.connectionState == ConnectionState.waiting &&
        !snapshot.hasData) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final document = snapshot.data;
    final data = document?.data();
    final verified = document != null &&
        document.exists &&
        !document.metadata.isFromCache &&
        data?['role'] == 'admin' &&
        data?['disabled'] != true;

    if (!verified) {
      return Scaffold(
        appBar: AppBar(title: const Text('Manajemen Pengguna')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(28),
            child: Text(
              'Halaman ini hanya dapat dibuka oleh administrator aktif. '
              'Pastikan status akun terverifikasi melalui internet.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    _scheduleInitialLoad();
    return _buildManagementPage(context);
  }

  Widget _buildManagementPage(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final users = _visibleUsers;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Manajemen Pengguna'),
        actions: [
          IconButton(
            tooltip: 'Muat ulang',
            onPressed: _loading || _loadingMore || _working
                ? null
                : () => _loadUsers(reset: true),
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _working ? null : () => _openUserForm(),
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('Tambah akun'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Kelola akun dan hak akses aplikasi.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _searchController,
                  onChanged: (value) => setState(() => _search = value),
                  decoration: InputDecoration(
                    hintText: 'Cari akun yang sudah dimuat...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _search.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Hapus pencarian',
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _search = '');
                            },
                            icon: const Icon(Icons.close_rounded),
                          ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '${_users.length} akun dimuat'
                  '${_nextPageToken == null ? '' : ' · masih ada halaman berikutnya'}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: Material(
                color: colors.errorContainer,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, color: colors.onErrorContainer),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _error!,
                          style: TextStyle(color: colors.onErrorContainer),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Coba lagi',
                        onPressed: _loading || _loadingMore
                            ? null
                            : () => _loadUsers(reset: true),
                        icon: Icon(Icons.refresh, color: colors.onErrorContainer),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Expanded(
            child: _loading && !_hasLoaded
                ? const Center(child: CircularProgressIndicator())
                : users.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(28),
                          child: Text(
                            _users.isEmpty
                                ? 'Belum ada akun pengguna.'
                                : 'Tidak ada akun yang cocok dengan pencarian.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: () => _loadUsers(reset: true),
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(20, 4, 20, 100),
                          itemCount: users.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final user = users[index];
                            final isSelf = user.uid ==
                                FirebaseAuth.instance.currentUser?.uid;
                            return Card(
                              margin: EdgeInsets.zero,
                              child: ListTile(
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 5,
                                ),
                                leading: CircleAvatar(
                                  backgroundColor: user.disabled
                                      ? colors.surfaceContainerHighest
                                      : colors.primaryContainer,
                                  foregroundColor: user.disabled
                                      ? colors.onSurfaceVariant
                                      : colors.onPrimaryContainer,
                                  child: Text(user.initials),
                                ),
                                title: Text(
                                  user.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                subtitle: Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        user.displayName.isNotEmpty
                                            ? user.email
                                            : 'UID: ${user.uid}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 4),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        children: [
                                          _RoleChip(role: user.role),
                                          _StatusChip(disabled: user.disabled),
                                          if (isSelf)
                                            const _SmallChip(label: 'Anda'),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Login terakhir: ${_formatDate(user.lastSignInTime)}',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                isThreeLine: true,
                                trailing: PopupMenuButton<String>(
                                  enabled: !_working,
                                  onSelected: (action) {
                                    switch (action) {
                                      case 'edit':
                                        _openUserForm(user: user);
                                      case 'toggle':
                                        _toggleDisabled(user);
                                      case 'delete':
                                        _deleteUser(user);
                                    }
                                  },
                                  itemBuilder: (context) => [
                                    const PopupMenuItem(
                                      value: 'edit',
                                      child: ListTile(
                                        leading: Icon(Icons.edit_outlined),
                                        title: Text('Ubah data'),
                                        dense: true,
                                      ),
                                    ),
                                    if (!isSelf)
                                      PopupMenuItem(
                                        value: 'toggle',
                                        child: ListTile(
                                          leading: Icon(
                                            user.disabled
                                                ? Icons.lock_open_outlined
                                                : Icons.block_outlined,
                                          ),
                                          title: Text(
                                            user.disabled
                                                ? 'Aktifkan akun'
                                                : 'Nonaktifkan akun',
                                          ),
                                          dense: true,
                                        ),
                                      ),
                                    if (!isSelf)
                                      const PopupMenuItem(
                                        value: 'delete',
                                        child: ListTile(
                                          leading: Icon(Icons.delete_outline),
                                          title: Text('Hapus akun'),
                                          dense: true,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
          ),
          if (_nextPageToken != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
              child: OutlinedButton.icon(
                onPressed: _loadingMore || _loading || _working
                    ? null
                    : () => _loadUsers(reset: false),
                icon: _loadingMore
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.expand_more_rounded),
                label: const Text('Muat 100 akun berikutnya'),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return const Scaffold(
        body: Center(child: Text('Silakan login kembali.')),
      );
    }

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .snapshots(includeMetadataChanges: true),
      builder: _buildAccessGate,
    );
  }
}

class _RoleChip extends StatelessWidget {
  const _RoleChip({required this.role});

  final String role;

  @override
  Widget build(BuildContext context) {
    return _SmallChip(label: AdminUser.roleLabel(role));
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.disabled});

  final bool disabled;

  @override
  Widget build(BuildContext context) {
    return _SmallChip(label: disabled ? 'Nonaktif' : 'Aktif');
  }
}

class _SmallChip extends StatelessWidget {
  const _SmallChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall,
      ),
    );
  }
}
