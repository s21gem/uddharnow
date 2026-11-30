import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/icons.dart';
import '../../core/labels.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';

final myReportsProvider = FutureProvider.autoDispose<List<Report>>((ref) => ref.watch(apiProvider).myReports());
final reportProvider = FutureProvider.autoDispose.family<Report, String>(
  (ref, id) => ref.watch(apiProvider).report(id),
);

const _steps = ['SUBMITTED', 'VERIFIED', 'DISPATCHED', 'RESOLVED'];
const _stepLabels = ['Received', 'Verified', 'Team on the way', 'Resolved'];
const _stepDetails = [
  'The command center has your report',
  'A dispatcher confirmed it and set the priority',
  'The nearest suitable unit is heading there',
  'Responders finished at the scene',
];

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

int _stage(Report r) => r.status == 'REJECTED' ? -1 : _steps.indexOf(r.status);

class MyReportsScreen extends ConsumerWidget {
  const MyReportsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    _listenForUpdates(ref);
    final reports = ref.watch(myReportsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('My reports'),
        leading: IconButton(
          icon: const Icon(Ic.back),
          onPressed: () => context.canPop() ? context.pop() : context.go('/'),
        ),
        actions: const [LiveDot()],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'report',
        backgroundColor: AppColors.rescue,
        foregroundColor: Colors.white,
        onPressed: () => context.push('/report'),
        icon: const Icon(Ic.report),
        label: const Text('New report'),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(myReportsProvider.future),
        child: AsyncBody(
          reports,
          (rows) => rows.isEmpty
              ? ListView(
                  children: const [
                    SizedBox(height: 80),
                    EmptyState(
                      icon: Ic.report,
                      title: 'No reports yet',
                      message: 'When you report a fire, flood, accident or blocked road, you can follow it here step by step.',
                    ),
                  ],
                )
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                      itemCount: rows.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, i) => Enter(index: i, child: _ReportCard(rows[i])),
                    ),
                  ),
                ),
          onRetry: () => ref.invalidate(myReportsProvider),
        ),
      ),
    );
  }
}

class _ReportCard extends StatelessWidget {
  final Report report;
  const _ReportCard(this.report);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final r = report;
    final stage = _stage(r);
    return SurfaceCard(
      padding: const EdgeInsets.all(14),
      onTap: () => context.push('/my-reports/${r.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconDisc(Ic.category(r.category, filled: true), AppColors.priority(r.priority), size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label(r.category), style: text.titleMedium),
                    Text(
                      r.area.isEmpty ? 'Location pinned on the map' : r.area,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall,
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(r.id, style: AppType.code(12, color: text.bodySmall?.color)),
                  const SizedBox(height: 2),
                  Text(ago(r.createdAt), style: text.bodySmall),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (stage < 0)
            const AppBadge('Closed without action', AppColors.inkFaint, icon: Ic.reject)
          else
            _MiniProgress(stage: stage),
        ],
      ),
    );
  }
}

/// Four short bars that fill as the report moves forward.
class _MiniProgress extends StatelessWidget {
  final int stage;
  const _MiniProgress({required this.stage});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final done = stage == 3;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            for (var i = 0; i < 4; i++) ...[
              if (i > 0) const SizedBox(width: 4),
              Expanded(
                child: AnimatedContainer(
                  duration: Motion.slow,
                  curve: Motion.ease,
                  height: 5,
                  decoration: BoxDecoration(
                    color: i <= stage ? (done ? AppColors.safe : AppColors.river) : scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        Text(
          _stepLabels[stage],
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: done ? AppColors.safe : AppColors.river),
        ),
      ],
    );
  }
}

class ReportDetailScreen extends ConsumerWidget {
  final String reportId;
  const ReportDetailScreen(this.reportId, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    _listenForUpdates(ref, reportId: reportId);
    final value = ref.watch(reportProvider(reportId));
    final api = ref.watch(apiProvider);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(reportId, style: AppType.code(17, color: Theme.of(context).colorScheme.onSurface)),
        leading: IconButton(
          icon: const Icon(Ic.back),
          onPressed: () => context.canPop() ? context.pop() : context.go('/my-reports'),
        ),
        actions: const [LiveDot()],
      ),
      body: AsyncBody(value, (r) {
        final reached = {for (final h in r.history) h.action: h.at};
        final stage = _stage(r);
        final time = DateFormat('d MMM, h:mm a');
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              children: [
                Enter(
                  child: Row(
                    children: [
                      IconDisc(
                        Ic.category(r.category, filled: true),
                        AppColors.priority(r.priority),
                        size: 56,
                        solid: true,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(label(r.category), style: text.headlineMedium),
                            Text(r.area.isEmpty ? 'Pinned on the map' : r.area, style: text.bodySmall),
                          ],
                        ),
                      ),
                      PriorityBadge(r.priority, solid: true),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Enter(index: 1, child: Text(r.description, style: text.bodyLarge)),
                if (r.photoUrl != null) ...[
                  const SizedBox(height: 14),
                  Enter(
                    index: 2,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(AppSpace.radius),
                      child: Image.network(api.mediaUrl(r.photoUrl), height: 220, fit: BoxFit.cover),
                    ),
                  ),
                ],
                const SizedBox(height: 26),
                const Eyebrow('Progress'),
                if (stage < 0)
                  SurfaceCard(
                    child: Row(
                      children: [
                        const IconDisc(Ic.reject, AppColors.inkFaint),
                        const SizedBox(width: 12),
                        Expanded(child: Text('Closed without action: ${r.history.last.note}', style: text.bodyMedium)),
                      ],
                    ),
                  )
                else
                  for (var i = 0; i < _steps.length; i++)
                    Enter(
                      index: 3 + i,
                      child: _ProgressStep(
                        title: _stepLabels[i],
                        detail: _stepDetails[i],
                        when: reached[_steps[i]] == null ? null : time.format(reached[_steps[i]]!),
                        done: i <= stage,
                        current: i == stage && stage < 3,
                        last: i == _steps.length - 1,
                      ),
                    ),
                const SizedBox(height: 18),
                const Eyebrow('Activity'),
                for (final h in r.history.reversed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 92,
                          child: Text(
                            h.at == null ? '' : time.format(h.at!),
                            style: AppType.code(11.5, color: text.bodySmall?.color),
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(label(h.action), style: text.titleSmall),
                              if (h.note.isNotEmpty) Text(h.note, style: text.bodySmall),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                if (r.isOpen) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => _followUp(context, ref, r),
                    icon: const Icon(Ic.note, size: 20),
                    label: const Text('Add an update'),
                  ),
                ],
              ],
            ),
          ),
        );
      }, onRetry: () => ref.invalidate(reportProvider(reportId))),
    );
  }

  Future<void> _followUp(BuildContext context, WidgetRef ref, Report r) async {
    final note = await askText(
      context,
      'What has changed?',
      hint: 'e.g. water is rising, fire spreading',
      minLength: 3,
      action: 'Send update',
    );
    if (note == null || !context.mounted) return;
    Uint8List? photo;
    String? name;
    if (await confirm(context, 'Add a photo?', action: 'Add photo')) {
      final file = await ImagePicker().pickImage(
        source: kIsWeb ? ImageSource.gallery : ImageSource.camera,
        maxWidth: 1600,
      );
      if (file != null) {
        photo = await file.readAsBytes();
        name = file.name;
      }
    }
    if (!context.mounted) return;
    await runAction(
      context,
      () => ref.read(apiProvider).followup(r.id, note, photoBytes: photo, photoName: name),
      success: 'Update sent',
    );
    ref.invalidate(reportProvider(r.id));
  }
}

class _ProgressStep extends StatelessWidget {
  final String title, detail;
  final String? when;
  final bool done, current, last;
  const _ProgressStep({
    required this.title,
    required this.detail,
    required this.when,
    required this.done,
    required this.current,
    required this.last,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final color = done ? (last ? AppColors.safe : AppColors.river) : scheme.outline;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 32,
            child: Column(
              children: [
                AnimatedContainer(
                  duration: Motion.slow,
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: done ? color : scheme.surface,
                    shape: BoxShape.circle,
                    border: Border.all(color: color, width: 2.5),
                  ),
                  child: done ? const Icon(Ic.check, size: 15, color: Colors.white) : null,
                ),
                if (!last) Expanded(child: Container(width: 2.5, color: done ? color : scheme.outline)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: text.titleMedium?.copyWith(color: done ? null : scheme.onSurfaceVariant),
                        ),
                      ),
                      if (when != null) Text(when!, style: AppType.code(11.5, color: scheme.onSurfaceVariant)),
                    ],
                  ),
                  Text(current ? '$detail - now' : detail, style: text.bodySmall),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
