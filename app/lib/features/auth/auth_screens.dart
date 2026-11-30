import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/icons.dart';
import '../../core/providers.dart';
import '../../core/router.dart' show homeFor;
import '../../core/theme.dart';
import '../../widgets/common.dart';

/// Show one-tap demo logins. On by default for the defense; turn off for a
/// public server with:  flutter build web --dart-define=DEMO_LOGINS=false
const bool kDemoLogins = bool.fromEnvironment('DEMO_LOGINS', defaultValue: true);

/// Fictional seed accounts (backend/data/seed/README.md). Test values only.
const _demoAccounts = [
  ('Dispatcher', 'Command', '01711000001', 'dispatch123', Ic.dispatcher, AppColors.ink),
  ('Citizen', 'Reports', '01811000002', 'citizen123', Ic.citizen, AppColors.river),
  ('Responder', 'Unit F-01', '01611000005', 'responder123', Ic.responder, AppColors.ember),
];

/// Logo: a road curving up to a point.
class BrandMark extends StatelessWidget {
  final double size;
  const BrandMark({super.key, this.size = 56});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: AppColors.rescue, borderRadius: BorderRadius.circular(size * 0.3)),
      child: CustomPaint(painter: _MarkPainter()),
    );
  }
}

class _MarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final white = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = w * 0.085;
    final road = Path()
      ..moveTo(w * 0.24, w * 0.82)
      ..cubicTo(w * 0.24, w * 0.56, w * 0.64, w * 0.66, w * 0.64, w * 0.44);
    canvas.drawPath(road, white);
    final point = Offset(w * 0.64, w * 0.30);
    canvas.drawCircle(point, w * 0.085, Paint()..color = Colors.white);
    canvas.drawCircle(
      point,
      w * 0.17,
      white
        ..strokeWidth = w * 0.04
        ..color = Colors.white.withValues(alpha: 0.55),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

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
  bool _hidden = true;

  Future<void> _demoLogin(String contact, String password) async {
    _contact.text = contact;
    _password.text = password;
    await _submit();
  }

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
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const BrandMark(size: 44),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text('UddharNow', style: AppType.heading(24, color: scheme.onSurface)),
                      ),
                      if (!serverAddressIsFixed())
                        IconButton(
                          tooltip: 'Server settings',
                          onPressed: () => context.push('/settings'),
                          icon: Icon(Ic.settings, color: scheme.onSurfaceVariant),
                        ),
                    ],
                  ).animate().fadeIn(duration: Motion.base),
                  const SizedBox(height: 28),
                  Enter(
                    child: Text(
                      register ? 'Create your account' : 'Report fast.\nRescue faster.\nTravel safer.',
                      style: AppType.heading(register ? 30 : 38, color: scheme.onSurface),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Enter(
                    index: 1,
                    child: Text(
                      register
                          ? 'Citizens can report hazards, follow responses and vote on road conditions.'
                          : 'দ্রুত রিপোর্ট, দ্রুত উদ্ধার - live hazards, closed roads and safe routes across Dhaka.',
                      style: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Enter(
                    index: 2,
                    child: SurfaceCard(
                      padding: const EdgeInsets.all(20),
                      child: Form(
                        key: _form,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (register) ...[
                              TextFormField(
                                controller: _name,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Full name',
                                  prefixIcon: Icon(Ic.user, size: 20),
                                ),
                                validator: (v) => (v ?? '').trim().length < 2 ? 'Enter your name' : null,
                              ),
                              const SizedBox(height: 12),
                            ],
                            TextFormField(
                              controller: _contact,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.telephoneNumber, AutofillHints.email],
                              decoration: const InputDecoration(
                                labelText: 'Phone or email',
                                hintText: '01XXXXXXXXX',
                                prefixIcon: Icon(Ic.phone, size: 20),
                              ),
                              validator: (v) => (v ?? '').trim().isEmpty ? 'Enter your phone number or email' : null,
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _password,
                              obscureText: _hidden,
                              decoration: InputDecoration(
                                labelText: 'Password',
                                helperText: register ? 'At least 8 characters with a letter and a digit' : null,
                                helperMaxLines: 2,
                                prefixIcon: const Icon(Ic.lock, size: 20),
                                suffixIcon: IconButton(
                                  tooltip: _hidden ? 'Show password' : 'Hide password',
                                  onPressed: () => setState(() => _hidden = !_hidden),
                                  icon: Icon(_hidden ? Ic.eye : Ic.eyeSlash, size: 20),
                                ),
                              ),
                              validator: (v) => (v ?? '').isEmpty ? 'Enter your password' : null,
                              onFieldSubmitted: (_) => _submit(),
                            ),
                            const SizedBox(height: 18),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: scheme.onSurface,
                                foregroundColor: scheme.surface,
                              ),
                              onPressed: _busy ? null : _submit,
                              child: AnimatedSwitcher(
                                duration: Motion.fast,
                                child: _busy
                                    ? SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(strokeWidth: 2.2, color: scheme.surface),
                                      )
                                    : Text(register ? 'Create account' : 'Log in'),
                              ),
                            ),
                            const SizedBox(height: 6),
                            TextButton(
                              onPressed: () => context.go(register ? '/login' : '/register'),
                              child: Text(
                                register ? 'I already have an account' : 'New here? Create a citizen account',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (!register && kDemoLogins) ...[
                    const SizedBox(height: 22),
                    Enter(index: 3, child: _DemoAccounts(onPick: _busy ? null : _demoLogin)),
                  ],
                  const SizedBox(height: 22),
                  Enter(
                    index: 4,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilledButton.icon(
                          onPressed: () => context.push('/report'),
                          icon: const Icon(Ic.report, size: 20),
                          label: const Text('Report emergency'),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: () => context.go('/'),
                          icon: const Icon(Ic.map, size: 20),
                          label: const Text('See live hazards and roads'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'No account needed to report or to see hazards and closed roads.',
                    textAlign: TextAlign.center,
                    style: text.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DemoAccounts extends StatelessWidget {
  final Future<void> Function(String contact, String password)? onPick;
  const _DemoAccounts({required this.onPick});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Eyebrow('Demo accounts - tap to log in'),
        Row(
          children: [
            for (final (i, (role, detail, contact, password, icon, color)) in _demoAccounts.indexed) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(
                child: SurfaceCard(
                  padding: const EdgeInsets.all(12),
                  onTap: onPick == null ? null : () => onPick!(contact, password),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      IconDisc(icon, color, size: 34),
                      const SizedBox(height: 10),
                      Text(role, style: text.titleSmall),
                      Text(detail, style: text.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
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
  bool? _ok;

  Future<void> _test() async {
    await ref.read(serverUrlProvider.notifier).set(_url.text);
    setState(() {
      _check = 'Checking...';
      _ok = null;
    });
    try {
      final health = await ref.read(apiProvider).health();
      setState(() {
        _ok = true;
        _check = 'Connected. Road maps ${health['road_graph'] ? 'loaded' : 'not loaded'}.';
      });
    } catch (e) {
      setState(() {
        _ok = false;
        _check = '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        leading: context.canPop()
            ? IconButton(icon: const Icon(Ic.back), onPressed: () => context.pop())
            : IconButton(icon: const Icon(Ic.map), onPressed: () => context.go(homeFor(session?.user.role ?? ''))),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (session != null) ...[
                Enter(
                  child: SurfaceCard(
                    child: Row(
                      children: [
                        IconDisc(Ic.user, AppColors.river, size: 48),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(session.user.name, style: text.titleMedium),
                              Text(
                                '${session.user.role.toLowerCase()} - ${session.user.contact}',
                                style: text.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: () async {
                            await ref.read(sessionProvider.notifier).signOut();
                            if (context.mounted) context.go('/login');
                          },
                          icon: const Icon(Ic.signOut, size: 18),
                          label: const Text('Log out'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
              ],
              if (!serverAddressIsFixed()) ...[
                Enter(index: 1, child: const Eyebrow('Server')),
                Enter(
                  index: 2,
                  child: SurfaceCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Server address', style: text.titleMedium),
                        const SizedBox(height: 4),
                        Text(
                          'The address of the UddharNow server, for example http://192.168.137.1:8000 '
                          'when it runs on a laptop hotspot.',
                          style: text.bodySmall,
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _url,
                          decoration: const InputDecoration(hintText: 'http://host:8000'),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _test,
                          icon: const Icon(Ic.live, size: 18),
                          label: const Text('Save and test connection'),
                        ),
                        AnimatedSize(
                          duration: Motion.base,
                          curve: Motion.ease,
                          child: _check == null
                              ? const SizedBox(width: double.infinity)
                              : Padding(
                                  padding: const EdgeInsets.only(top: 12),
                                  child: Row(
                                    children: [
                                      Icon(
                                        _ok == false ? Ic.warning : Ic.check,
                                        size: 18,
                                        color: _ok == false
                                            ? AppColors.rescue
                                            : _ok == true
                                            ? AppColors.safe
                                            : AppColors.inkFaint,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(child: Text(_check!, style: text.bodyMedium)),
                                    ],
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
              ],
              Text(
                'Map data (c) OpenStreetMap contributors. Fonts: Bricolage Grotesque, Hind Siliguri, IBM Plex Mono (SIL OFL).',
                style: text.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
