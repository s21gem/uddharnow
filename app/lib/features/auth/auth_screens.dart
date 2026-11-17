import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/router.dart' show homeFor;
import '../../core/theme.dart';
import '../../widgets/common.dart';

class LoginScreen extends ConsumerStatefulWidget {
  final bool register;
  const LoginScreen({super.key, this.register = false});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _contact = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final api = ref.read(apiProvider);
    await runAction(context, () async {
      final (token, user) = widget.register
          ? await api.register(_name.text, _contact.text, _password.text)
          : await api.login(_contact.text, _password.text);
      await ref.read(sessionProvider.notifier).signIn(token, user);
    });
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final register = widget.register;
    return Scaffold(
      appBar: AppBar(title: Text(register ? 'Create account' : 'Log in'), actions: [
        IconButton(onPressed: () => context.push('/settings'), icon: const Icon(Icons.settings)),
      ]),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Form(
              key: _form,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Icon(Icons.health_and_safety, size: 64, color: AppColors.critical),
                const SizedBox(height: 8),
                Text('UddharNow', textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineMedium),
                const Text('Report Fast. Rescue Faster. Travel Safer.', textAlign: TextAlign.center),
                const SizedBox(height: 24),
                if (register) ...[
                  TextFormField(
                    controller: _name,
                    decoration: const InputDecoration(labelText: 'Full name'),
                    validator: (v) => (v ?? '').trim().length < 2 ? 'Enter your name' : null,
                  ),
                  const SizedBox(height: 12),
                ],
                TextFormField(
                  controller: _contact,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Phone (01XXXXXXXXX) or email'),
                  validator: (v) => (v ?? '').trim().isEmpty ? 'Required' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _password,
                  obscureText: true,
                  decoration: InputDecoration(labelText: register ? 'Password (8+ letters and digits)' : 'Password'),
                  validator: (v) => (v ?? '').isEmpty ? 'Required' : null,
                  onFieldSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _busy ? null : _submit,
                  child: _busy
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : Text(register ? 'Create account' : 'Log in'),
                ),
                TextButton(
                  onPressed: () => context.go(register ? '/login' : '/register'),
                  child: Text(register ? 'I already have an account' : 'Create a citizen account'),
                ),
                const Divider(height: 32),
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: AppColors.critical),
                  onPressed: () => context.push('/report'),
                  icon: const Icon(Icons.emergency),
                  label: const Text('Report emergency without login'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => context.go('/'),
                  icon: const Icon(Icons.map),
                  label: const Text('See alerts and roads'),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});
  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late final _url = TextEditingController(text: ref.read(serverUrlProvider));
  String? _check;

  Future<void> _test() async {
    await ref.read(serverUrlProvider.notifier).set(_url.text);
    setState(() => _check = 'Checking...');
    try {
      final health = await ref.read(apiProvider).health();
      setState(() => _check = 'Connected. Road graph: ${health['road_graph'] ? 'loaded' : 'not loaded'}.');
    } catch (e) {
      setState(() => _check = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        // Opened from a link there is nothing to go back to: offer the home screen.
        leading: context.canPop()
            ? null
            : IconButton(icon: const Icon(Icons.home), onPressed: () => context.go(homeFor(session?.user.role ?? ''))),
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Server address', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        const Text('For the defense demo, use the laptop\'s address on its hotspot. '
            'With Windows Mobile hotspot this is usually http://192.168.137.1:8000'),
        const SizedBox(height: 8),
        TextField(controller: _url, decoration: const InputDecoration(labelText: 'http://host:8000')),
        const SizedBox(height: 8),
        FilledButton.icon(onPressed: _test, icon: const Icon(Icons.wifi_tethering), label: const Text('Save and test')),
        if (_check != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_check!)),
        const Divider(height: 32),
        if (session != null) ...[
          ListTile(
            leading: const Icon(Icons.person),
            title: Text(session.user.name),
            subtitle: Text('${session.user.role} - ${session.user.contact}'),
          ),
          OutlinedButton.icon(
            onPressed: () async {
              await ref.read(sessionProvider.notifier).signOut();
              if (context.mounted) context.go('/login');
            },
            icon: const Icon(Icons.logout),
            label: const Text('Log out'),
          ),
        ],
        const SizedBox(height: 24),
        const Text('Map data (c) OpenStreetMap contributors.', style: TextStyle(fontSize: 12)),
      ]),
    );
  }
}
