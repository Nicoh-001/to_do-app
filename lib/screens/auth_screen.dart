// lib/screens/auth_screen.dart
import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import 'home_screen.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _isRegister = false;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    // ensure users box open
    AuthService.init();
  }

  void _show(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _submit() async {
    final u = _userCtrl.text.trim();
    final p = _passCtrl.text;
    if (u.isEmpty || p.isEmpty) {
      _show('Enter username and password');
      return;
    }
    setState(() => _loading = true);
    if (_isRegister) {
      final ok = await AuthService.register(u, p);
      if (!ok) {
        _show('Username already exists');
      } else {
        _show('Account created. Logging in...');
        // auto-login
        final logged = await AuthService.login(u, p);
        if (logged) _goHome(u);
      }
    } else {
      final ok = await AuthService.login(u, p);
      if (!ok) {
        _show('Invalid credentials');
      } else {
        _goHome(u);
      }
    }
    setState(() => _loading = false);
  }

  void _goHome(String username) {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => HomeScreen(username: username)),
    );
  }

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = _isRegister ? 'Create account' : 'Login';
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            TextField(controller: _userCtrl, decoration: const InputDecoration(labelText: 'Username')),
            const SizedBox(height: 8),
            TextField(controller: _passCtrl, decoration: const InputDecoration(labelText: 'Password'), obscureText: true),
            const SizedBox(height: 12),
            Row(
              children: [
                Checkbox(value: _isRegister, onChanged: (v) => setState(() => _isRegister = v ?? false)),
                const Text('Register new account'),
              ],
            ),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: _loading ? null : _submit,
              child: _loading ? const CircularProgressIndicator() : Text(title),
            ),
            const SizedBox(height: 16),
            TextButton(
              onPressed: () {
                // show warning about local-only account
                showDialog(context: context, builder: (_) => AlertDialog(
                  title: const Text('Note'),
                  content: const Text('Accounts are stored locally on this device only. If you uninstall the app you may lose data unless you backup tasks.'),
                  actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('OK'))],
                ));
              },
              child: const Text('About local accounts'),
            )
          ],
        ),
      ),
    );
  }
}
