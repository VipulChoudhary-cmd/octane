import 'package:flutter/material.dart';
import 'package:octane/features/stations/nearby_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:octane/core/config/env_config.dart';
import 'package:octane/features/stations/history.dart';
import 'package:octane/features/auth/auth_controller.dart';

// Native Image loading is lazy within the paged ListView; thumbnails decode at
// a bounded size. The existing sanitized byte route remains the image source.
final evidenceImageProvider = Provider<ImageProvider Function(String)>(
  (ref) => (url) => NetworkImage(url),
);

class EvidenceImage extends ConsumerStatefulWidget {
  const EvidenceImage({required this.path, this.fullScreen = false, super.key});
  final String path;
  final bool fullScreen;
  @override
  ConsumerState<EvidenceImage> createState() => _EvidenceImageState();
}

class _EvidenceImageState extends ConsumerState<EvidenceImage> {
  int _attempt = 0;
  @override
  Widget build(BuildContext context) {
    final uri = Uri.parse(EnvConfig.apiBaseUrl).resolve(widget.path);
    final url =
        (widget.fullScreen
                ? uri
                : uri.replace(
                  queryParameters: {...uri.queryParameters, 'preview': 'true'},
                ))
            .toString();
    // Segregate decoded public images on account changes and moderation refreshes.
    final epoch = ref.watch(discoveryRevisionProvider);
    ref.watch(authControllerProvider);
    final generation = ref.read(authControllerProvider.notifier).generation;
    final scoped =
        Uri.parse(url).replace(fragment: '$epoch-$generation').toString();
    final source = ref.watch(evidenceImageProvider)(scoped);
    return Image(
      image: ResizeImage.resizeIfNeeded(
        widget.fullScreen ? null : 480,
        null,
        source,
      ),
      key: ValueKey((scoped, _attempt)),
      fit: widget.fullScreen ? BoxFit.contain : BoxFit.cover,
      frameBuilder:
          (_, child, frame, synchronous) =>
              frame != null || synchronous
                  ? child
                  : const Center(child: CircularProgressIndicator()),
      loadingBuilder:
          (_, child, progress) =>
              progress == null
                  ? child
                  : const Center(child: CircularProgressIndicator()),
      errorBuilder:
          (_, __, ___) => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.broken_image_outlined),
                const Text('Image could not load'),
                TextButton(
                  onPressed: () async {
                    await source.evict();
                    if (mounted) setState(() => _attempt++);
                  },
                  child: const Text('Retry image'),
                ),
              ],
            ),
          ),
    );
  }
}

void openEvidence(
  BuildContext context,
  Map<String, dynamic> evidence, {
  String? ownerId,
}) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder:
          (_) => Consumer(
            builder: (context, ref, _) {
              if (ownerId != null &&
                  ref.watch(authControllerProvider).userId != ownerId) {
                return Scaffold(
                  appBar: AppBar(title: const Text('Photograph')),
                  body: const Center(
                    child: Text(
                      'Account changed. Reopen your photographic history.',
                    ),
                  ),
                );
              }
              return Scaffold(
                appBar: AppBar(title: const Text('Report photograph')),
                body: Column(
                  children: [
                    Expanded(
                      child: SizedBox.expand(
                        child: InteractiveViewer(
                          minScale: .5,
                          maxScale: 5,
                          child: EvidenceImage(
                            path: evidence['image_url'] as String,
                            fullScreen: true,
                          ),
                        ),
                      ),
                    ),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(context).height * .32,
                      ),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          'Uploaded ${historyDate(evidence['uploaded_at'])}\n'
                          'Report ${historyDate(evidence['reported_at'])} · Report location: ${evidence['verification_status']}\n'
                          '${reportSummary(evidence)}\nHistorical evidence; availability may have changed.',
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
    ),
  );
}

class EvidenceTile extends StatelessWidget {
  const EvidenceTile({required this.evidence, this.ownerId, super.key});
  final Map<String, dynamic> evidence;
  final String? ownerId;
  @override
  Widget build(BuildContext context) => Card(
    child: InkWell(
      onTap:
          evidence['image_url'] == null
              ? null
              : () => openEvidence(context, evidence, ownerId: ownerId),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 180,
            width: double.infinity,
            child:
                evidence['image_url'] == null
                    ? const Center(
                      child: Text('Photograph is not publicly visible'),
                    )
                    : EvidenceImage(path: evidence['image_url'] as String),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              '${evidence['station_name']}\nUploaded ${historyDate(evidence['uploaded_at'])}\n'
              'Report ${historyDate(evidence['reported_at'])} · Report location: ${evidence['verification_status']}\n${reportSummary(evidence)}'
              '${evidence['publicly_visible'] == false ? '\nNot publicly visible' : ''}'
              '${evidence['moderation_reason'] == null ? '' : '\n${evidence['moderation_reason']}'}',
            ),
          ),
        ],
      ),
    ),
  );
}
