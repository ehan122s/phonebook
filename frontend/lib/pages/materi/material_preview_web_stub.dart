import 'package:flutter/material.dart';

class NativeMaterialPreviewBody extends StatelessWidget {
  final Map<String, dynamic> material;
  final String ext;
  final String previewUrl;
  final VoidCallback onDownload;

  const NativeMaterialPreviewBody({
    super.key,
    required this.material,
    required this.ext,
    required this.previewUrl,
    required this.onDownload,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.description_outlined, size: 52),
            const SizedBox(height: 12),
            const Text(
              'Pratinjau dibuka melalui tab browser pada versi Web.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: onDownload,
              icon: const Icon(Icons.download_rounded),
              label: const Text('Unduh File'),
            ),
          ],
        ),
      ),
    );
  }
}
