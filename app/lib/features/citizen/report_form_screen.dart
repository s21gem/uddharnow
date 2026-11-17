import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/labels.dart';
import '../../core/location.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../widgets/city_map.dart';
import '../../widgets/common.dart';

/// Single-screen report form: photo, category, urgency, road impact, text, pin.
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
  Uint8List? _photo;
  String? _photoName;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    currentPosition().then((p) {
      if (mounted && p != null && insideDhaka(p) && _pin == null) setState(() => _pin = p);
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
    if (_category == null) return showMessage(context, 'Choose what is happening', error: true);
    if (text.length < meta.descriptionMin) {
      return showMessage(context, 'Describe it in at least ${meta.descriptionMin} characters', error: true);
    }
    if (_pin == null) return showMessage(context, 'Set the location on the map or pick an area', error: true);
    setState(() => _busy = true);
    final guest = ref.read(sessionProvider) == null;
    Report? report;
    await runAction(context, () async {
      report = await ref.read(apiProvider).submitReport(
            category: _category!, urgency: _urgency, roadImpact: _impact, description: text,
            lat: _pin!.latitude, lng: _pin!.longitude, area: _area,
            deviceId: guest ? ref.read(deviceIdProvider) : null, photoBytes: _photo, photoName: _photoName,
          );
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (report == null) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.check_circle, color: AppColors.clear, size: 40),
        title: Text('Report ${report!.id} sent'),
        content: Text('Priority ${label(report!.priority)}. '
            '${report!.duplicateOf != null ? 'A similar report is already open nearby; responders will see both. ' : ''}'
            '${guest ? 'Log in next time to follow its progress.' : 'You can follow it in My reports.'}'),
        actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      ),
    );
    if (!mounted) return;
    if (guest) {
      context.pop();
    } else {
      context.pushReplacement('/my-reports/${report!.id}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final metaValue = ref.watch(metaProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Report a hazard')),
      body: AsyncBody(metaValue, (meta) => _form(context, meta), onRetry: () => ref.invalidate(metaProvider)),
    );
  }

  Widget _section(String title, Widget child) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          child,
        ]),
      );

  Widget _form(BuildContext context, Meta meta) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(padding: const EdgeInsets.all(16), children: [
          _section(
            'Photo (optional)',
            _photo == null
                ? Container(
                    height: 120,
                    decoration: BoxDecoration(border: Border.all(color: Colors.grey), borderRadius: BorderRadius.circular(12)),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      if (!kIsWeb)
                        TextButton.icon(
                            onPressed: () => _pickPhoto(ImageSource.camera),
                            icon: const Icon(Icons.photo_camera),
                            label: const Text('Take photo')),
                      TextButton.icon(
                          onPressed: () => _pickPhoto(ImageSource.gallery),
                          icon: const Icon(Icons.photo_library),
                          label: const Text('Choose photo')),
                    ]),
                  )
                : Stack(children: [
                    ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.memory(_photo!, height: 160, width: double.infinity, fit: BoxFit.cover)),
                    Positioned(
                      right: 4,
                      top: 4,
                      child: IconButton.filled(
                          onPressed: () => setState(() => _photo = null), icon: const Icon(Icons.close), tooltip: 'Remove'),
                    ),
                  ]),
          ),
          _section(
            'What is happening?',
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final c in meta.categories)
                ChoiceChip(
                  avatar: Icon(categoryIcon(c), size: 18),
                  label: Text(label(c)),
                  selected: _category == c,
                  onSelected: (_) => setState(() => _category = c),
                ),
            ]),
          ),
          _section(
            'How urgent?',
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: [for (final u in meta.urgencyLevels) ButtonSegment(value: u, label: Text(label(u)))],
              selected: {_urgency},
              onSelectionChanged: (s) => setState(() => _urgency = s.first),
            ),
          ),
          _section(
            'Effect on the road',
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'NONE', label: Text('Road clear'), icon: Icon(Icons.directions_car)),
                ButtonSegment(value: 'PARTIAL', label: Text('Partly blocked'), icon: Icon(Icons.warning_amber)),
                ButtonSegment(value: 'BLOCKED', label: Text('Blocked'), icon: Icon(Icons.block)),
              ],
              selected: {_impact},
              onSelectionChanged: (s) => setState(() => _impact = s.first),
            ),
          ),
          _section(
            'Describe it',
            TextField(
              controller: _description,
              maxLines: 4,
              maxLength: meta.descriptionMax,
              decoration: const InputDecoration(
                  hintText: 'What is happening, landmarks, is anyone trapped? Bangla or English is fine.'),
            ),
          ),
          _section(
            'Location - tap the map to move the pin',
            Column(children: [
              SizedBox(
                height: 220,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: CityMap(
                    key: ValueKey(_pin == null),
                    center: _pin ?? dhakaCentre,
                    zoom: _pin == null ? 12 : 15,
                    pin: _pin,
                    onMapTap: (p) => setState(() {
                      _pin = p;
                      _area = '';
                    }),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _area.isEmpty ? null : _area,
                decoration: const InputDecoration(labelText: 'Or pick an area'),
                items: [for (final a in meta.areas) DropdownMenuItem(value: a.name, child: Text(a.name))],
                onChanged: (name) {
                  final area = meta.areas.firstWhere((a) => a.name == name);
                  setState(() {
                    _area = area.name;
                    _pin = LatLng(area.lat, area.lng);
                  });
                },
              ),
            ]),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppColors.critical, minimumSize: const Size.fromHeight(52)),
            onPressed: _busy ? null : () => _submit(meta),
            icon: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.send),
            label: const Text('Send report'),
          ),
        ]),
      ),
    );
  }
}
