import 'package:flutter/material.dart';

import 'material_preview_web_stub.dart'
    if (dart.library.io) 'material_preview_native.dart';

/// Halaman pratinjau materi langsung di dalam aplikasi/APK
/// untuk PDF, Gambar, Teks, Google Drive, dan Dokumen Office.
class MaterialPreviewPage extends StatelessWidget {
  final Map<String, dynamic> material;
  final String ext;
  final String previewUrl;
  final VoidCallback onDownload;

  const MaterialPreviewPage({
    super.key,
    required this.material,
    required this.ext,
    required this.previewUrl,
    required this.onDownload,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final title = (material['title'] ?? 'Pratinjau Materi').toString();

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF121814) : Colors.white,
      appBar: AppBar(
        backgroundColor: isDark
            ? const Color(0xFF1B462B)
            : const Color(0xFF245C3A),
        foregroundColor: Colors.white,
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: 'Unduh File',
            onPressed: onDownload,
            icon: const Icon(Icons.download_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: NativeMaterialPreviewBody(
          material: material,
          ext: ext,
          previewUrl: previewUrl,
          onDownload: onDownload,
        ),
      ),
    );
  }
}
