import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/icons.dart';
import '../../core/labels.dart';
import '../../core/location.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../widgets/city_map.dart';
import '../../widgets/common.dart';

const _impacts = [
  ('NONE', 'Road open', 'Traffic can pass'),
  ('PARTIAL', 'Slow', 'One lane or shallow water'),
  ('BLOCKED', 'Blocked', 'No vehicles can pass'),
];

/// Report form: category, urgency, road impact, description, location, photo.
class ReportFormScreen extends ConsumerStatefulWidget {
  const ReportFormScreen({super.key});
  @override
  ConsumerState<ReportFormScreen> createState() => _ReportFormScreenState();
}

class _ReportFormScreenState extends ConsumerState<ReportFormScreen> {
  final _description = TextEditingController();
  String? _category;
  String _urgency = 'HIGH';
  String _impact = 'NONE';
  LatLng? _pin;
  String _area = '';
  String? _placeLabel;
  Timer? _labelTimer;
  Uint8List? _photo;
  String? _photoName;
  bool _busy = false;
  Report? _sent;

  @override
  void initState() {
    super.initState();
    _useMyLocation(silent: true);
  }

  @override
  void dispose() {
    _labelTimer?.cancel();
    super.dispose();
  }

  Future<void> _useMyLocation({bool silent = false}) async {
    final p = await currentPosition();
    if (!mounted) return;
    if (p != null && insideDhaka(p)) {
      _setPin(p);
    } else if (!silent) {
      showMessage(context, 'Location is off or outside Dhaka. Tap the map or pick an area instead.', error: true);
    }
  }

  void _setPin(LatLng point, {String area = ''}) {
    setState(() {
      _pin = point;
      _area = area;
      _placeLabel = area.isEmpty ? null : area;
    });
    if (area.isNotEmpty) return;
    _labelTimer?.cancel();
    _labelTimer = Timer(const Duration(milliseconds: 250), () async {
      try {
        final label = await ref.read(apiProvider).placeName(point.latitude, point.longitude);
        if (mounted && _pin == point) setState(() => _placeLabel = label);
      } catch (_) {}
    });
  }

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final file = await ImagePicker().pickImage(source: source, maxWidth: 1600, imageQuality: 85);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      setState(() {
        _photo = bytes;
        _photoName = file.name;
      });
    } catch (e) {
      if (mounted) showMessage(context, 'Could not get a photo: $e', error: true);
    }
  }

  Future<void> _submit(Meta meta) async {
    final text = _description.text.trim();
    if (_category == null) return showMessage(context, 'Choose what is happening first', error: true);
    if (text.length < meta.descriptionMin) {
      return showMessage(context, 'Describe it in at least ${meta.descriptionMin} characters', error: true);
    }
    if (_pin == null) return showMessage(context, 'Set the location: tap the map or pick an area', error: true);
    setState(() => _busy = true);
    final guest = ref.read(sessionProvider) == null;
    Report? report;
    await runAction(context, () async {
      report = await ref
          .read(apiProvider)
          .submitReport(
            category: _category!,
            urgency: _urgency,
            roadImpact: _impact,
            description: text,
            lat: _pin!.latitude,
            lng: _pin!.longitude,
            area: _area,
            deviceId: guest ? ref.read(deviceIdProvider) : null,
            photoBytes: _photo,
            photoName: _photoName,
          );
    });
    if (!mounted) return;
    setState(() {
      _busy = false;
      _sent = report;
    });
  }

  @override
  Widget build(BuildContext context) {
    final metaValue = ref.watch(metaProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(_sent == null ? 'Report a hazard' : 'Report sent'),
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Ic.close),
          onPressed: () => context.canPop() ? context.pop() : context.go('/'),
        ),
      ),
      body: AnimatedSwitcher(
        duration: Motion.slow,
        switchInCurve: Motion.ease,
        child: _sent != null
            ? _Sent(report: _sent!, guest: ref.watch(sessionProvider) == null)
            : AsyncBody(metaValue, (meta) => _form(context, meta), onRetry: () => ref.invalidate(metaProvider)),
      ),
      bottomNavigationBar: _sent != null || metaValue.value == null
          ? null
          : SafeArea(
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                onPressed: _busy ? null : () => _submit(metaValue.value!),
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                      )
                    : const Icon(Ic.send, size: 20),
                label: Text(_busy ? 'Sending...' : 'Send report', style: const TextStyle(fontSize: 16.5)),
              ),
            ),
    );
  }

  Widget _section(int index, String title, Widget child, {String? hint}) => Enter(
    index: index,
    child: Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          if (hint != null) Text(hint, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 10),
          child,
        ],
      ),
    ),
  );

  Widget _form(BuildContext context, Meta meta) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            _section(
              0,
              'What is happening?',
              LayoutBuilder(
                builder: (context, size) {
                  final columns = size.maxWidth > 480 ? 4 : 3;
                  final tile = (size.maxWidth - (columns - 1) * 10) / columns;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final c in meta.categories)
                        SizedBox(
                          width: tile,
                          child: _ChoiceTile(
                            icon: Ic.category(c, filled: _category == c),
                            label: label(c),
                            selected: _category == c,
                            color: AppColors.ink,
                            onTap: () => setState(() => _category = c),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
            _section(
              1,
              'How urgent?',
              Row(
                children: [
                  for (final u in meta.urgencyLevels)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: _Segment(
                          label: label(u),
                          color: AppColors.priority(u),
                          selected: _urgency == u,
                          onTap: () => setState(() => _urgency = u),
                        ),
                      ),
                    ),
                ],
              ),
              hint: 'Critical = life in danger right now',
            ),
            _section(
              2,
              'Is the road affected?',
              Row(
                children: [
                  for (final (value, name, detail) in _impacts)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: _ChoiceTile(
                          icon: Ic.road(value == 'NONE' ? 'CLEAR' : value),
                          label: name,
                          detail: detail,
                          selected: _impact == value,
                          color: AppColors.road(value == 'NONE' ? 'CLEAR' : value),
                          onTap: () => setState(() => _impact = value),
                        ),
                      ),
                    ),
                ],
              ),
              hint: 'Blocked roads are shown to everyone and routed around',
            ),
            _section(
              3,
              'Describe it',
              TextField(
                controller: _description,
                maxLines: 4,
                minLines: 3,
                maxLength: meta.descriptionMax,
                decoration: const InputDecoration(
                  hintText: 'What do you see? Landmarks? Is anyone trapped or hurt? Bangla or English is fine.',
                ),
              ),
            ),
            _section(
              4,
              'Where?',
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppSpace.radius),
                    child: SizedBox(
                      height: 210,
                      child: CityMap(
                        key: ValueKey(_pin == null),
                        center: _pin ?? dhakaCentre,
                        zoom: _pin == null ? 12 : 16,
                        pin: _pin,
                        onMapTap: (p) => _setPin(p),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Icon(Ic.pin, size: 18, color: _pin == null ? scheme.onSurfaceVariant : AppColors.rescue),
                      const SizedBox(width: 8),
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: Motion.fast,
                          child: Text(
                            _pin == null ? 'Tap the map to drop a pin' : (_placeLabel ?? 'Finding the street name...'),
                            key: ValueKey(_placeLabel ?? _pin.toString()),
                            style: text.titleSmall,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _useMyLocation,
                        icon: const Icon(Ic.locate, size: 18),
                        label: const Text('My location'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 38,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final a in meta.areas)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(a.name),
                              selected: _area == a.name,
                              onSelected: (_) => _setPin(LatLng(a.lat, a.lng), area: a.name),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              hint: 'Drop the pin where the hazard is, not where you are standing',
            ),
            _section(
              5,
              'Photo (optional)',
              _photo == null
                  ? Row(
                      children: [
                        if (!kIsWeb) ...[
                          Expanded(
                            child: _PhotoButton(
                              icon: Ic.camera,
                              label: 'Take photo',
                              onTap: () => _pickPhoto(ImageSource.camera),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: _PhotoButton(
                            icon: Ic.image,
                            label: 'Choose photo',
                            onTap: () => _pickPhoto(ImageSource.gallery),
                          ),
                        ),
                      ],
                    )
                  : Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(AppSpace.radius),
                          child: Image.memory(_photo!, height: 190, width: double.infinity, fit: BoxFit.cover),
                        ),
                        Positioned(
                          right: 8,
                          top: 8,
                          child: IconButton.filled(
                            style: IconButton.styleFrom(backgroundColor: Colors.black54),
                            onPressed: () => setState(() => _photo = null),
                            icon: const Icon(Ic.close, color: Colors.white),
                            tooltip: 'Remove photo',
                          ),
                        ),
                      ],
                    ),
              hint: 'For your privacy, the location hidden inside the photo is removed',
            ),
          ],
        ),
      ),
    );
  }
}

class _ChoiceTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? detail;
  final bool selected;
  final Color color;
  final VoidCallback onTap;
  const _ChoiceTile({
    required this.icon,
    required this.label,
    this.detail,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      child: Pressable(
        onTap: onTap,
        child: AnimatedContainer(
          duration: Motion.fast,
          curve: Motion.ease,
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
          decoration: BoxDecoration(
            color: selected ? color : scheme.surface,
            borderRadius: BorderRadius.circular(AppSpace.radius),
            border: Border.all(color: selected ? color : scheme.outline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 24, color: selected ? Colors.white : color),
              const SizedBox(height: 10),
              Text(
                label,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: selected ? Colors.white : scheme.onSurface,
                ),
              ),
              if (detail != null)
                Text(
                  detail!,
                  maxLines: 2,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.25,
                    color: selected ? Colors.white.withValues(alpha: 0.85) : scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  const _Segment({required this.label, required this.color, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      child: Pressable(
        onTap: onTap,
        radius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: Motion.fast,
          height: 50,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? color : scheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: selected ? color : scheme.outline),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!selected)
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                ),
              if (!selected) const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(fontWeight: FontWeight.w700, color: selected ? Colors.white : scheme.onSurface),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PhotoButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _PhotoButton({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(vertical: 22),
      child: Column(
        children: [
          Icon(icon, size: 26),
          const SizedBox(height: 6),
          Text(label, style: Theme.of(context).textTheme.titleSmall),
        ],
      ),
    );
  }
}

/// Shown after a report is sent.
class _Sent extends StatelessWidget {
  final Report report;
  final bool guest;
  const _Sent({required this.report, required this.guest});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final reduced = Motion.reduced(context);
    Widget check = Container(
      width: 96,
      height: 96,
      decoration: const BoxDecoration(color: AppColors.safe, shape: BoxShape.circle),
      child: const Icon(Ic.check, color: Colors.white, size: 52),
    );
    if (!reduced) {
      check = check.animate().scale(begin: const Offset(0.4, 0.4), duration: 520.ms, curve: Curves.elasticOut);
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(24),
          children: [
            Center(child: check),
            const SizedBox(height: 22),
            Enter(
              index: 1,
              child: Text('Help is being organised', style: text.headlineMedium, textAlign: TextAlign.center),
            ),
            const SizedBox(height: 8),
            Enter(
              index: 2,
              child: Text(
                'Report ${report.id} reached the command center with ${label(report.priority).toLowerCase()} priority.'
                '${report.duplicateOf != null ? ' Others reported this too, so responders already know.' : ''}',
                style: text.bodyLarge,
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 26),
            Enter(
              index: 3,
              child: guest
                  ? FilledButton.icon(
                      onPressed: () => context.go('/login'),
                      icon: const Icon(Ic.signIn, size: 20),
                      label: const Text('Log in to follow future reports'),
                    )
                  : FilledButton.icon(
                      onPressed: () => context.pushReplacement('/my-reports/${report.id}'),
                      icon: const Icon(Ic.timer, size: 20),
                      label: const Text('Follow this report'),
                    ),
            ),
            const SizedBox(height: 10),
            Enter(
              index: 4,
              child: OutlinedButton(onPressed: () => context.go('/'), child: const Text('Back to the map')),
            ),
          ],
        ),
      ),
    );
  }
}
