import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../models/managed_user.dart';
import '../services/user_management_service.dart';

class UserManagementPage extends StatefulWidget {
  const UserManagementPage({super.key, this.service});

  final UserManagementService? service;

  @override
  State<UserManagementPage> createState() => _UserManagementPageState();
}

class _UserManagementPageState extends State<UserManagementPage> {
  late final UserManagementService _service =
      widget.service ?? UserManagementService();

  List<ManagedUser> _users = const [];
  bool _loading = true;
  bool _busy = false;
  bool _truncated = false;
  String? _error;

  String get _currentUid => FirebaseAuth.instance.currentUser?.uid ?? '';

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  Future<void> _loadUsers({bool showLoading = true}) async {
    if (showLoading && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final result = await _service.listUsers();
      if (!mounted) return;
      setState(() {
        _users = result.users;
        _truncated = result.truncated;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _friendlyError(error);
      });
    }
  }

  String _friendlyError(Object error) {
    if (error is FirebaseFunctionsException) {
      switch (error.code) {
        case 'unauthenticated':
          return 'Sesi login tidak tersedia. Silakan login kembali.';
        case 'permission-denied':
          return 'Fitur ini hanya dapat digunakan oleh administrator aktif.';
        case 'not-found':
          return 'Cloud Function manageUsers belum di-deploy ke Firebase.';
        case 'unavailable':
          return 'Layanan Firebase sedang tidak tersedia. Coba lagi.';
        case 'invalid-argument':
        case 'failed-precondition':
          return error.message ?? 'Permintaan tidak dapat diproses.';
        default:
          return error.message ??
              'Pengelolaan pengguna gagal (${error.code}).';
      }
    }
    if (error is FormatException) return error.message;
    return 'Gagal memuat atau mengubah pengguna. Periksa koneksi dan deployment Functions.';
  }

  Future<void> _runAction(
    Future<void> Function() action, {
    required String successMessage,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      await _loadUsers(showLoading: false);
      if (mounted) _showMessage(successMessage);
    } catch (error) {
      if (mounted) _showMessage(_friendlyError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _editOrCreate({ManagedUser? user}) async {
    if (_busy) return;
    final values = await showDialog<_UserFormValues>(
      context: context,
      builder: (_) => _UserEditorDialog(
        user: user,
        isCurrentUser: user?.uid == _currentUid,
      ),
    );
    if (values == null || !mounted) return;

    if (user == null) {
      await _runAction(
        () => _service.createUser(
          email: values.email,
          password: values.password,
          displayName: values.displayName,
          role: values.role,
        ),
        successMessage: 'Akun pengguna berhasil dibuat.',
      );
    } else {
      final email = values.email == user.email ? null : values.email;
      final displayName = values.displayName == user.displayName
          ? null
          : values.displayName;
      final role = values.role == user.role ? null : values.role;
      if (email == null && displayName == null && role == null) return;
      await _runAction(
        () => _service.updateUser(
          uid: user.uid,
          email: email,
          displayName: displayName,
          role: role,
        ),
        successMessage: 'Data pengguna berhasil diperbarui.',
      );
    }
  }

  Future<void> _toggleDisabled(ManagedUser user) async {
    if (_busy || user.uid == _currentUid) return;
    final nextDisabled = !user.disabled;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(nextDisabled ? 'Nonaktifkan akun?' : 'Aktifkan akun?'),
        content: Text(
          nextDisabled
              ? 'Pengguna ${user.email} tidak dapat login sampai akun diaktifkan kembali.'
              : 'Pengguna ${user.email} akan dapat login kembali.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(nextDisabled ? 'Nonaktifkan' : 'Aktifkan'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    await _runAction(
      () => _service.setDisabled(uid: user.uid, disabled: nextDisabled),
      successMessage: nextDisabled
          ? 'Akun pengguna dinonaktifkan.'
          : 'Akun pengguna diaktifkan kembali.',
    );
  }

  Future<void> _deleteUser(ManagedUser user) async {
    if (_busy || user.uid == _currentUid) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hapus akun pengguna?'),
        content: Text(
          'Akun ${user.email} akan dihapus dari Firebase Authentication dan daftar pengguna. Tindakan ini tidak dapat dibatalkan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    await _runAction(
      () => _service.deleteUser(user.uid),
      successMessage: 'Akun pengguna berhasil dihapus.',
    );
  }

  String _roleLabel(String role) {
    switch (role) {
      case 'admin':
        return 'Administrator';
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
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Kelola Pengguna'),
        actions: [
          IconButton(
            tooltip: 'Muat ulang',
            onPressed: _busy ? null : () => _loadUsers(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : () => _editOrCreate(),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Tambah akun'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.cloud_off_outlined, size: 42),
                        const SizedBox(height: 12),
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _busy ? null : () => _loadUsers(),
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Coba lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: () => _loadUsers(showLoading: false),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      if (_truncated)
                        Card(
                          color: colors.secondaryContainer,
                          child: const Padding(
                            padding: EdgeInsets.all(14),
                            child: Text(
                              'Daftar yang dikembalikan Firebase dibatasi 1.000 akun pertama. Sebagian akun mungkin tidak ditampilkan.',
                            ),
                          ),
                        ),
                      Text(
                        '${_users.length} akun pengguna',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 10),
                      if (_users.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 36),
                          child: Center(
                            child: Text('Belum ada akun pengguna.'),
                          ),
                        ),
                      for (final user in _users)
                        Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor: user.disabled
                                  ? colors.errorContainer
                                  : colors.primaryContainer,
                              child: Icon(
                                user.disabled
                                    ? Icons.person_off_outlined
                                    : Icons.person_outline_rounded,
                                color: user.disabled
                                    ? colors.onErrorContainer
                                    : colors.onPrimaryContainer,
                              ),
                            ),
                            title: Text(
                              user.displayName.isEmpty
                                  ? user.email
                                  : user.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${user.email}\n${_roleLabel(user.role)}'
                              '${user.disabled ? ' · Nonaktif' : ''}',
                            ),
                            isThreeLine: true,
                            trailing: PopupMenuButton<_UserAction>(
                              enabled: !_busy,
                              onSelected: (action) {
                                switch (action) {
                                  case _UserAction.edit:
                                    _editOrCreate(user: user);
                                    break;
                                  case _UserAction.toggleDisabled:
                                    _toggleDisabled(user);
                                    break;
                                  case _UserAction.delete:
                                    _deleteUser(user);
                                    break;
                                }
                              },
                              itemBuilder: (context) => [
                                const PopupMenuItem(
                                  value: _UserAction.edit,
                                  child: Text('Edit'),
                                ),
                                if (user.uid != _currentUid)
                                  PopupMenuItem(
                                    value: _UserAction.toggleDisabled,
                                    child: Text(
                                      user.disabled
                                          ? 'Aktifkan akun'
                                          : 'Nonaktifkan akun',
                                    ),
                                  ),
                                if (user.uid != _currentUid)
                                  const PopupMenuItem(
                                    value: _UserAction.delete,
                                    child: Text('Hapus akun'),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      if (_busy)
                        const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: Center(child: CircularProgressIndicator()),
                        ),
                    ],
                  ),
                ),
    );
  }
}

enum _UserAction { edit, toggleDisabled, delete }

class _UserFormValues {
  const _UserFormValues({
    required this.email,
    required this.displayName,
    required this.role,
    this.password = '',
  });

  final String email;
  final String displayName;
  final String role;
  final String password;
}

class _UserEditorDialog extends StatefulWidget {
  const _UserEditorDialog({
    required this.user,
    required this.isCurrentUser,
  });

  final ManagedUser? user;
  final bool isCurrentUser;

  @override
  State<_UserEditorDialog> createState() => _UserEditorDialogState();
}

class _UserEditorDialogState extends State<_UserEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _emailController;
  late final TextEditingController _nameController;
  final _passwordController = TextEditingController();
  late String _role;
  bool _obscurePassword = true;

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(text: widget.user?.email ?? '');
    _nameController = TextEditingController(
      text: widget.user?.displayName ?? '',
    );
    _role = widget.user?.role ?? 'viewer';
  }

  @override
  void dispose() {
    _emailController.dispose();
    _nameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      _UserFormValues(
        email: _emailController.text.trim(),
        displayName: _nameController.text.trim(),
        role: _role,
        password: _passwordController.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.user != null;
    return AlertDialog(
      title: Text(editing ? 'Edit akun' : 'Tambah akun'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    final email = value?.trim() ?? '';
                    if (!email.contains('@')) {
                      return 'Masukkan alamat email yang valid.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _nameController,
                  decoration: const InputDecoration(
                    labelText: 'Nama tampilan',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (!editing) ...[
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _passwordController,
                    obscureText: _obscurePassword,
                    decoration: InputDecoration(
                      labelText: 'Kata sandi awal',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword,
                        ),
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                    validator: (value) {
                      if ((value ?? '').length < 8) {
                        return 'Kata sandi minimal 8 karakter.';
                      }
                      return null;
                    },
                  ),
                ],
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _role,
                  decoration: const InputDecoration(
                    labelText: 'Role',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'belum_diatur',
                      child: Text('Belum diatur'),
                    ),
                    DropdownMenuItem(
                      value: 'admin',
                      child: Text('Administrator'),
                    ),
                    DropdownMenuItem(
                      value: 'operator',
                      child: Text('Operator'),
                    ),
                    DropdownMenuItem(
                      value: 'viewer',
                      child: Text('Viewer'),
                    ),
                  ],
                  onChanged: widget.isCurrentUser
                      ? null
                      : (value) {
                          if (value != null) setState(() => _role = value);
                        },
                ),
                if (widget.isCurrentUser)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Role administrator pada akun yang sedang digunakan tidak dapat diubah dari sesi ini.',
                      style: TextStyle(fontSize: 12),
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
          onPressed: _submit,
          child: Text(editing ? 'Simpan' : 'Buat akun'),
        ),
      ],
    );
  }
}
