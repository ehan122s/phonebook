import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../constants/api_constants.dart';
import '../../services/token_storage_service.dart';
class NativeMaterialPreviewBody extends StatefulWidget {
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
  State<NativeMaterialPreviewBody> createState() =>
      _NativeMaterialPreviewBodyState();
}

class _NativeMaterialPreviewBodyState extends State<NativeMaterialPreviewBody> {
  final PdfViewerController _pdfController = PdfViewerController();
  WebViewController? _webController;

  bool _isLoading = false;
  String? _errorMessage;
  String? _textContent;
  Uint8List? _memoryBytes;
  Uint8List? _pdfBytes;

  bool get _isMobileWebViewSupported => Platform.isAndroid || Platform.isIOS;

  bool get _isPdf => widget.ext == 'pdf';
  bool get _isImage =>
      const {'jpg', 'jpeg', 'png', 'webp', 'gif'}.contains(widget.ext);
  bool get _isText => const {'txt', 'md', 'csv'}.contains(widget.ext);
  bool get _isOffice =>
      const {'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx'}.contains(widget.ext);

  bool get _isGoogleDrive {
    final lower = widget.previewUrl.toLowerCase();
    return lower.contains('drive.google.com') ||
        lower.contains('docs.google.com');
  }

  @override
  void initState() {
    super.initState();
    _initPreview();
  }

  @override
  void dispose() {
    _pdfController.dispose();
    super.dispose();
  }

  Uint8List? _decodeDataUriBytes() {
    final dataUri = (widget.material['file_data_uri'] ?? '').toString().trim();
    if (!dataUri.contains(',')) return null;
    try {
      return base64Decode(dataUri.split(',').last);
    } catch (_) {
      return null;
    }
  }

  String _buildViewerUrlForWebView() {
    final url = widget.previewUrl.trim();
    if (url.isEmpty) return '';

    if (_isGoogleDrive) {
      // Ubah tautan Google Drive /view menjadi /preview agar pas di layar APK
      return url.replaceFirst(RegExp(r'/view(\?.*)?$'), '/preview');
    }
    if (_isOffice) {
      return 'https://docs.google.com/gview?embedded=true&url=${Uri.encodeComponent(url)}';
    }
    return url;
  }

  Future<void> _initPreview() async {
    _memoryBytes = _decodeDataUriBytes();

    if (_isImage) {
      return;
    }

    if (_isPdf && !_isGoogleDrive) {
      await _loadPdfBytes();
      return;
    }

    if (_isText) {
      await _loadTextContent();
      return;
    }

    if ((_isOffice || _isGoogleDrive) &&
        _isMobileWebViewSupported &&
        widget.previewUrl.startsWith('http')) {
      _initWebView(_buildViewerUrlForWebView());
    }
  }

  Future<void> _loadPdfBytes() async {
    if (_memoryBytes != null) {
      setState(() {
        _pdfBytes = _memoryBytes;
      });
      return;
    }
    if (!widget.previewUrl.startsWith('http')) {
      setState(() {
        _errorMessage = 'URL pratinjau PDF tidak tersedia.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final token = await TokenStorageService.getToken();
      final headers = <String, String>{'Accept': 'application/pdf, */*'};
      if (token.isNotEmpty &&
          !token.startsWith('offline_') &&
          !token.startsWith('google_session_')) {
        headers['Authorization'] = 'Bearer $token';
      }

      final res = await http
          .get(Uri.parse(widget.previewUrl), headers: headers)
          .timeout(const Duration(seconds: 25));

      if (!mounted) return;
      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
        final bytes = res.bodyBytes;
        final isPdfHeader = bytes.length >= 4 &&
            bytes[0] == 0x25 &&
            bytes[1] == 0x50 &&
            bytes[2] == 0x44 &&
            bytes[3] == 0x46;
        if (!isPdfHeader) {
          setState(() {
            _isLoading = false;
            _errorMessage =
                'File dari server bukan PDF yang valid. Silakan Unduh File atau Buka di Browser.';
          });
          return;
        }
        setState(() {
          _pdfBytes = bytes;
          _isLoading = false;
        });
      } else {
        setState(() {
          _isLoading = false;
          _errorMessage =
              'Gagal mengunduh pratinjau PDF (HTTP ${res.statusCode}).';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Gagal memuat PDF: $e';
      });
    }
  }

  Future<void> _loadTextContent() async {
    if (_memoryBytes != null) {
      setState(() {
        _textContent = utf8.decode(_memoryBytes!, allowMalformed: true);
      });
      return;
    }
    if (!widget.previewUrl.startsWith('http')) {
      setState(() {
        _textContent = (widget.material['description'] ?? '').toString();
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final targetUri = Uri.parse(widget.previewUrl);
      final apiHost =
          Uri.tryParse(ApiConstants.baseUrl)?.host.toLowerCase() ?? '';
      final headers = <String, String>{};
      if (apiHost.isNotEmpty && targetUri.host.toLowerCase() == apiHost) {
        final token = await TokenStorageService.getToken();
        if (token.isNotEmpty && !token.startsWith('offline_')) {
          headers['Authorization'] = 'Bearer $token';
        }
      }
      final res = await http
          .get(targetUri, headers: headers.isEmpty ? null : headers)
          .timeout(const Duration(seconds: 20));
      if (!mounted) return;
      if (res.statusCode == 200) {
        setState(() {
          _textContent = utf8.decode(res.bodyBytes, allowMalformed: true);
          _isLoading = false;
        });
      } else {
        setState(() {
          _errorMessage = 'Gagal memuat isi berkas (HTTP ${res.statusCode}).';
          _isLoading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Gagal memuat teks materi: $e';
        _isLoading = false;
      });
    }
  }

  void _initWebView(String targetUrl) {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (uri == null || uri.scheme.toLowerCase() != 'https') {
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onPageStarted: (_) {
            if (mounted) setState(() => _isLoading = true);
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _isLoading = false);
          },
          onWebResourceError: (err) {
            if (mounted && err.isForMainFrame == true) {
              setState(() {
                _isLoading = false;
                _errorMessage =
                    'Pratinjau dokumen gagal dimuat (${err.description}). Anda tetap bisa mengunduh file ini.';
              });
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(targetUrl));

    _webController = ctrl;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (_isImage) {
      return _buildImageView(isDark);
    }

    if (_isPdf && !_isGoogleDrive) {
      return _buildPdfView(isDark);
    }

    if (_isText) {
      return _buildTextView(isDark);
    }

    if (_webController != null) {
      return Stack(
        children: [
          WebViewWidget(controller: _webController!),
          if (_isLoading)
            const LinearProgressIndicator(
              minHeight: 3,
              color: Color(0xFF2E7D32),
            ),
          if (_errorMessage != null)
            Container(
              color: isDark ? const Color(0xFF121814) : Colors.white,
              padding: const EdgeInsets.all(24),
              child: _buildFallbackInfo(isDark),
            ),
        ],
      );
    }

    return _buildFallbackInfo(isDark);
  }

  Widget _buildImageView(bool isDark) {
    return Container(
      width: double.infinity,
      height: double.infinity,
      color: isDark ? const Color(0xFF121814) : const Color(0xFFF6F8F5),
      child: InteractiveViewer(
        minScale: 0.8,
        maxScale: 4.5,
        child: Center(
          child: _memoryBytes != null
              ? Image.memory(_memoryBytes!, fit: BoxFit.contain)
              : widget.previewUrl.startsWith('http')
              ? Image.network(
                  widget.previewUrl,
                  fit: BoxFit.contain,
                  loadingBuilder: (context, child, progress) {
                    if (progress == null) return child;
                    return const Center(
                      child: CircularProgressIndicator(color: Color(0xFF2E7D32)),
                    );
                  },
                  errorBuilder: (_, _, _) => _buildFallbackInfo(isDark),
                )
              : _buildFallbackInfo(isDark),
        ),
      ),
    );
  }

  Widget _buildPdfView(bool isDark) {
    if (_isLoading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: Color(0xFF2E7D32)),
            SizedBox(height: 14),
            Text('Memuat dokumen PDF...'),
          ],
        ),
      );
    }
    if (_errorMessage != null) {
      return _buildFallbackInfo(isDark);
    }
    if (_pdfBytes != null) {
      return SfPdfViewer.memory(
        _pdfBytes!,
        controller: _pdfController,
        onDocumentLoadFailed: (details) {
          if (mounted) {
            setState(() {
              _errorMessage =
                  'Viewer PDF membutuhkan restart aplikasi penuh (flutter run) setelah penambahan plugin: ${details.description}';
            });
          }
        },
      );
    }
    return _buildFallbackInfo(isDark);
  }

  Widget _buildTextView(bool isDark) {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFF2E7D32)),
      );
    }
    if (_errorMessage != null) {
      return _buildFallbackInfo(isDark);
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: SelectableText(
        (_textContent ?? '').isNotEmpty
            ? _textContent!
            : 'Tidak ada isi teks pada materi ini.',
        style: TextStyle(
          fontSize: 15,
          height: 1.55,
          color: isDark ? Colors.white : const Color(0xFF1E2923),
        ),
      ),
    );
  }

  Widget _buildFallbackInfo(bool isDark) {
    final title = (widget.material['title'] ?? 'Materi Edukasi').toString();
    final desc = (widget.material['description'] ?? '').toString().trim();
    final fileName = (widget.material['file_name'] ?? 'Dokumen').toString();
    final viewerUrl = _buildViewerUrlForWebView();

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.description_outlined,
                size: 56,
                color: Color(0xFF2E7D32),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : const Color(0xFF1E2923),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                fileName,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  color: isDark ? Colors.white70 : Colors.grey.shade700,
                ),
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Text(
                  _errorMessage!,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: Colors.red.shade400),
                ),
              ],
              if (desc.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  desc,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.5,
                    color: isDark ? Colors.white70 : Colors.black87,
                  ),
                ),
              ],
              const SizedBox(height: 22),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  ElevatedButton.icon(
                    onPressed: widget.onDownload,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2E7D32),
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: const Text('Unduh File'),
                  ),
                  if (viewerUrl.startsWith('http'))
                    OutlinedButton.icon(
                      onPressed: () async {
                        await launchUrl(
                          Uri.parse(viewerUrl),
                          mode: LaunchMode.externalApplication,
                        );
                      },
                      icon: const Icon(Icons.open_in_new_rounded, size: 18),
                      label: const Text('Buka di Browser'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
