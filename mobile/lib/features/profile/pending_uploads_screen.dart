import 'package:octane/core/theme/components.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octane/features/auth/auth_controller.dart';
import 'package:octane/features/stations/history.dart';
import 'package:octane/features/stations/photo_queue_controller.dart';
import 'package:octane/features/stations/pending_evidence_upload.dart';

class PendingUploadsScreen extends ConsumerWidget {
  const PendingUploadsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(authControllerProvider.select((s) => s.userId));
    final queue = ref.watch(photoQueueProvider);
    final controller = ref.read(photoQueueProvider.notifier);
    return Scaffold(
      appBar: AppBar(title: const Text('Pending uploads')),
      body:
          account == null
              ? const Center(
                child: Text('Log in to view your pending photographs.'),
              )
              : queue.when(
                skipLoadingOnReload: false,
                loading: () => const Center(child: CircularProgressIndicator()),
                error:
                    (_, __) => Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text('Local uploads could not be loaded.'),
                          TextButton(
                            onPressed: controller.refresh,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                data:
                    (items) => RefreshIndicator(
                      onRefresh: controller.refresh,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(16),
                        children: [
                          if (items.isEmpty)
                            const Notice(
                              icon: Icons.cloud_done_outlined,
                              'No pending photographs. Reports are already saved on the server.',
                            ),
                          for (final item in items)
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Image.file(
                                      File(item.image.path),
                                      height: 120,
                                      width: double.infinity,
                                      fit: BoxFit.cover,
                                      errorBuilder:
                                          (_, __, ___) => const Text(
                                            'Local photo unavailable',
                                          ),
                                    ),
                                    Text('Report ${item.reportId}'),
                                    Text(
                                      'Created ${historyDate(item.createdAt)} · ${item.status} · Attempts ${item.attemptCount}',
                                    ),
                                    if (item.error != null)
                                      Notice(item.error!, error: true),
                                    Wrap(
                                      spacing: 12,
                                      children: [
                                        TextButton(
                                          onPressed:
                                              !item.retryable ||
                                                      controller.busy.contains(
                                                        item.id,
                                                      )
                                                  ? null
                                                  : () async {
                                                    try {
                                                      await controller.retry(
                                                        item,
                                                      );
                                                    } catch (_) {
                                                      if (context.mounted) {
                                                        ScaffoldMessenger.of(
                                                          context,
                                                        ).showSnackBar(
                                                          const SnackBar(
                                                            content: Text(
                                                              'Local upload state could not be saved. Refresh and try again.',
                                                            ),
                                                          ),
                                                        );
                                                      }
                                                    }
                                                  },
                                          child: Text(
                                            controller.busy.contains(item.id)
                                                ? 'Uploading…'
                                                : 'Retry photo',
                                          ),
                                        ),
                                        TextButton(
                                          onPressed:
                                              controller.busy.contains(item.id)
                                                  ? null
                                                  : () async {
                                                    final discard = await showDialog<
                                                      bool
                                                    >(
                                                      context: context,
                                                      builder:
                                                          (
                                                            context,
                                                          ) => AlertDialog(
                                                            scrollable: true,
                                                            title: const Text(
                                                              'Discard local photo?',
                                                            ),
                                                            content: const Text(
                                                              'Your report and any photo already accepted by the server remain saved.',
                                                            ),
                                                            actions: [
                                                              TextButton(
                                                                onPressed:
                                                                    () => Navigator.pop(
                                                                      context,
                                                                      false,
                                                                    ),
                                                                child:
                                                                    const Text(
                                                                      'Cancel',
                                                                    ),
                                                              ),
                                                              FilledButton(
                                                                onPressed:
                                                                    () => Navigator.pop(
                                                                      context,
                                                                      true,
                                                                    ),
                                                                child:
                                                                    const Text(
                                                                      'Discard',
                                                                    ),
                                                              ),
                                                            ],
                                                          ),
                                                    );
                                                    if (discard == true &&
                                                        ref
                                                                .read(
                                                                  authControllerProvider,
                                                                )
                                                                .userId ==
                                                            account) {
                                                      try {
                                                        await controller
                                                            .discard(item);
                                                        if (ref
                                                                .read(
                                                                  pendingEvidenceUploadProvider,
                                                                )
                                                                ?.id ==
                                                            item.id) {
                                                          ref
                                                              .read(
                                                                pendingEvidenceUploadProvider
                                                                    .notifier,
                                                              )
                                                              .state = null;
                                                        }
                                                      } catch (_) {
                                                        if (context.mounted) {
                                                          ScaffoldMessenger.of(
                                                            context,
                                                          ).showSnackBar(
                                                            const SnackBar(
                                                              content: Text(
                                                                'Could not discard the local photo. Try again.',
                                                              ),
                                                            ),
                                                          );
                                                        }
                                                      }
                                                    }
                                                  },
                                          child: const Text('Discard'),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
              ),
    );
  }
}
