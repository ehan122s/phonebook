import 'package:flutter/material.dart';

class KthPage extends StatelessWidget {
  final bool isEmbedded;

  const KthPage({super.key, this.isEmbedded = false});

  static const Color _primary = Color(0xFF245C3A);
  static const Color _secondary = Color(0xFF4F8A5B);
  static const Color _lightGreen = Color(0xFFE8F2E8);
  static const Color _lightBackground = Color(0xFFF7F9F6);

  Widget _buildContent(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final background = isDark ? const Color(0xFF121814) : _lightBackground;
    final cardBackground = isDark ? const Color(0xFF1E2822) : Colors.white;
    final surfaceBackground = isDark ? const Color(0xFF18221B) : _lightGreen;
    final borderColor = isDark
        ? const Color(0xFF2E3D34)
        : const Color(0xFFE1EAE0);
    final primaryText = isDark ? Colors.white : const Color(0xFF24352A);
    final secondaryText = isDark ? Colors.white70 : const Color(0xFF66766A);
    final horizontalPadding = MediaQuery.sizeOf(context).width >= 800
        ? 32.0
        : 18.0;

    return ColoredBox(
      color: background,
      child: SafeArea(
        top: false,
        bottom: !isEmbedded,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                24,
                horizontalPadding,
                32,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: isDark
                            ? const [Color(0xFF1D472D), Color(0xFF245C3A)]
                            : const [_primary, _secondary],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 58,
                          height: 58,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: const Icon(
                            Icons.groups_rounded,
                            color: Colors.white,
                            size: 32,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Kelompok Tani Hutan (KTH)',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 22,
                                  height: 1.2,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 7),
                              Text(
                                'Ruang informasi dan pengelolaan kelompok tani hutan.',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.9),
                                  fontSize: 15,
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: cardBackground,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: borderColor),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: surfaceBackground,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(
                            Icons.eco_rounded,
                            color: isDark ? const Color(0xFF81C784) : _primary,
                            size: 25,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Halaman KTH siap dikembangkan',
                                style: TextStyle(
                                  color: primaryText,
                                  fontSize: 18,
                                  height: 1.3,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Fitur pengelolaan data Kelompok Tani Hutan akan segera hadir pada tahap berikutnya.',
                                style: TextStyle(
                                  color: secondaryText,
                                  fontSize: 16,
                                  height: 1.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (isEmbedded) return _buildContent(context);

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF121814) : _lightBackground,
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF1E2822) : _primary,
        foregroundColor: Colors.white,
        title: const Text(
          'Kelompok Tani Hutan (KTH)',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        leading: IconButton(
          tooltip: 'Kembali',
          onPressed: Navigator.of(context).canPop()
              ? () => Navigator.of(context).pop()
              : null,
          icon: const Icon(Icons.arrow_back_rounded),
        ),
      ),
      body: _buildContent(context),
    );
  }
}
