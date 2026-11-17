import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/labels.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';

final myReportsProvider = FutureProvider.autoDispose<List<Report>>((ref) => ref.watch(apiProvider).myReports());
final reportProvider = FutureProvider.autoDispose.family<Report, String>((ref, id) => ref.watch(apiProvider).report(id));

/// Refresh the citizen's reports when any of their incidents changes.
void _listenForUpdates(WidgetRef ref, {String? reportId}) {
  ref.listen(liveEventsProvider, (_, next) {
    final type = next.value?.type ?? '';
    if (type.startsWith('report.') || type.startsWith('incident.') || type == 'reconnected') {
      ref.invalidate(myReportsProvider);
      if (reportId != null) ref.invalidate(reportProvider(reportId));
    }
  });
}

class MyReportsScreen extends ConsumerWidget {
  const MyReportsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    _listenForUpdates(ref);
    final reports = ref.watch(myReportsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('My reports'), actions: const [LiveDot()]),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(myReportsProvider.future),
        child: AsyncBody(
          reports,
          (rows) => rows.isEmpty
              ? ListView(children: const [Padding(padding: EdgeInsets.all(32), child: Text('You have not sent any reports yet.'))])
              : ListView.builder(
                  padding: const EdgeInsets.all(8),
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final r = rows[i];
                    return Card(
                      child: ListTile(
                        leading: Icon(categoryIcon(r.category), color: AppColors.priority(r.priority), size: 32),
                        title: Text('${label(r.category)} - ${r.area.isEmpty ? r.id : r.area}'),
                        subtitle: Text('${r.id} - ${ago(r.createdAt)}', maxLines: 1),
                        trailing: StatusBadge(r.status),
                        onTap: () => context.push('/my-reports/${r.id}'),
                      ),
                    );
                  },
                ),
          onRetry: () => ref.invalidate(myReportsProvider),
        ),
      ),
    );
  }
}

class ReportDetailScreen extends ConsumerWidget {
  final String reportId;
  const ReportDetailScreen(this.reportId, {super.key});

  static const _steps = ['SUBMITTED', 'VERIFIED', 'DISPATCHED', 'RESOLVED'];
  static const _stepLabels = ['Report received', 'Verified and prioritised', 'Response team dispatched', 'Resolved'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    _listenForUpdates(ref, reportId: reportId);
    final value = ref.watch(reportProvider(reportId));
    final api = ref.watch(apiProvider);
    return Scaffold(
      appBar: AppBar(title: Text(reportId), actions: const [LiveDot()]),
      body: AsyncBody(value, (r) {
        final reached = {for (final h in r.history) h.action: h.at};
        final current = r.status == 'REJECTED' ? -1 : _steps.indexOf(r.status);
        final time = DateFormat('d MMM, h:mm a');
        return ListView(padding: const EdgeInsets.all(16), children: [
          Row(children: [
            Icon(categoryIcon(r.category), size: 32, color: AppColors.priority(r.priority)),
            const SizedBox(width: 8),
            Expanded(child: Text(label(r.category), style: Theme.of(context).textTheme.titleLarge)),
            PriorityBadge(r.priority),
          ]),
          const SizedBox(height: 8),
          Text(r.description),
          if (r.area.isNotEmpty) Text(r.area, style: const TextStyle(color: Colors.grey)),
          if (r.photoUrl != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.network(api.mediaUrl(r.photoUrl), height: 200, fit: BoxFit.cover)),
            ),
          const Divider(height: 32),
          if (r.status == 'REJECTED')
            ListTile(
              leading: const Icon(Icons.cancel, color: Colors.grey),
              title: const Text('Closed without action'),
              subtitle: Text(r.history.last.note),
            )
          else
            for (var i = 0; i < _steps.length; i++)
              ListTile(
                leading: Icon(i <= current ? Icons.check_circle : Icons.radio_button_unchecked,
                    color: i <= current ? AppColors.clear : Colors.grey),
                title: Text(_stepLabels[i]),
                subtitle: reached[_steps[i]] == null ? null : Text(time.format(reached[_steps[i]]!)),
              ),
          const Divider(height: 32),
          Text('Activity', style: Theme.of(context).textTheme.titleMedium),
          for (final h in r.history.reversed)
            ListTile(
              dense: true,
              title: Text(label(h.action)),
              subtitle: Text([if (h.at != null) time.format(h.at!), if (h.note.isNotEmpty) h.note].join(' - ')),
            ),
          if (r.isOpen) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => _followUp(context, ref, r),
              icon: const Icon(Icons.add_comment),
              label: const Text('Add an update'),
            ),
          ],
        ]);
      }, onRetry: () => ref.invalidate(reportProvider(reportId))),
    );
  }

  Future<void> _followUp(BuildContext context, WidgetRef ref, Report r) async {
    final note = await askText(context, 'What has changed?', hint: 'e.g. water is rising, fire spreading', minLength: 3);
    if (note == null || !context.mounted) return;
    Uint8List? photo;
    String? name;
    if (await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(title: const Text('Add a photo?'), actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('No')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Yes')),
          ]),
        ) ==
        true) {
      final file = await ImagePicker().pickImage(source: kIsWeb ? ImageSource.gallery : ImageSource.camera, maxWidth: 1600);
      if (file != null) {
        photo = await file.readAsBytes();
        name = file.name;
      }
    }
    if (!context.mounted) return;
    await runAction(context, () => ref.read(apiProvider).followup(r.id, note, photoBytes: photo, photoName: name),
        success: 'Update sent');
    ref.invalidate(reportProvider(r.id));
  }
}
