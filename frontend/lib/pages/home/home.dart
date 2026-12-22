import 'package:flutter/material.dart';

import '../ai/ai_agent_page.dart';
import '../dashboard/dashboard.dart';
import '../laporan/laporan.dart';
import '../jadwal/jadwal.dart';
import '../materi/materi.dart';
import '../kth/kth_page.dart';

import '../../services/app_update_service.dart';
import '../../widgets/bottom_nav.dart';
import '../../widgets/motion_ui.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with SingleTickerProviderStateMixin {
  // Timing & Easing untuk perpindahan tab halus tanpa overlap/kedipan:
  // Exit selesai lebih dulu di 35% awal di bawah layer tujuan, Enter masuk di atasnya.
  static const Duration _transitionDuration = MotionSpec.page;
  static const Curve _smoothEasing = MotionSpec.easeOut;

  int selectedIndex = 0;
  int? _previousIndex;
  bool _isAnimating = false;
  final List<int> _tabHistory = [0];

  late final List<Widget?> _pages;
  late final AnimationController _transitionCtrl;
  late final Animation<double> _enterFadeAnim;
  late final Animation<double> _enterSlideAnim;
  late final Animation<double> _exitFadeAnim;

  @override
  void initState() {
    super.initState();
    _pages = List<Widget?>.filled(5, null);
    _pages[0] = DashboardPage(onNavigate: changePage);

    _transitionCtrl = AnimationController(
      vsync: this,
      duration: _transitionDuration,
    );

    // Page Exit: cepat meredup di lapisan bawah sebelum halaman tujuan penuh
    _exitFadeAnim = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _transitionCtrl,
        curve: const Interval(0.0, 0.35, curve: MotionSpec.easeIn),
      ),
    );

    // Page Enter: fade + slide ringan 12px di lapisan teratas
    _enterFadeAnim = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _transitionCtrl,
        curve: const Interval(0.15, 1.0, curve: _smoothEasing),
      ),
    );

    _enterSlideAnim = Tween<double>(begin: 12.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _transitionCtrl,
        curve: _smoothEasing,
      ),
    );

    // Hanya bersihkan _previousIndex saat animasi benar-benar COMPLETED
    _transitionCtrl.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        if (mounted) {
          setState(() {
            _isAnimating = false;
            _previousIndex = null;
          });
        }
      }
    });

    // Pengecekan pembaruan aplikasi secara otomatis dan non-blocking
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        AppUpdateService.instance.checkAndShowUpdateDialog(context);
      }
    });
  }

  @override
  void dispose() {
    _transitionCtrl.dispose();
    super.dispose();
  }

  Widget _pageAt(int index) {
    final cachedPage = _pages[index];
    if (cachedPage != null) return cachedPage;

    final page = switch (index) {
      0 => DashboardPage(onNavigate: changePage),
      1 => const LaporanPage(),
      2 => JadwalPage(
          onBack: _handleChildBackNavigation,
          onNavigate: changePage,
        ),
      3 => const MateriPage(hasBottomNav: true),
      4 => const KthPage(isEmbedded: true, hasBottomNav: true),
      _ => throw RangeError.index(index, _pages, 'index'),
    };
    _pages[index] = page;
    return page;
  }

  void _handleChildBackNavigation() {
    if (_tabHistory.length > 1) {
      _tabHistory.removeLast();
      final target = _tabHistory.last;
      changePage(target, recordHistory: false);
    } else if (selectedIndex != 0) {
      changePage(0);
    }
  }

  void changePage(int index, {bool recordHistory = true}) {
    if (index < 0 || index > 4 || index == selectedIndex) return;

    // Pastikan widget halaman tujuan sudah siap di cache sebelum transisi dimulai
    _pageAt(index);

    final bool reduce = MotionSpec.reduceMotion(context);
    final int oldIndex = selectedIndex;
    _transitionCtrl.stop();

    if (reduce) {
      setState(() {
        _previousIndex = null;
        selectedIndex = index;
        _isAnimating = false;
        if (recordHistory && (_tabHistory.isEmpty || _tabHistory.last != index)) {
          _tabHistory.add(index);
        }
      });
      return;
    }

    setState(() {
      _previousIndex = oldIndex;
      selectedIndex = index;
      _isAnimating = true;

      if (recordHistory) {
        if (_tabHistory.isEmpty || _tabHistory.last != index) {
          _tabHistory.add(index);
        }
      }
    });

    _transitionCtrl.forward(from: 0.0);
  }

  Widget _buildTransitionedPage({
    required Widget child,
    required Color bgColor,
    required bool isCurrent,
    required bool isPrevious,
    required bool activeTransition,
  }) {
    final double opacity;
    final double translateY;

    if (!activeTransition) {
      opacity = isCurrent ? 1.0 : 0.0;
      translateY = 0.0;
    } else if (isCurrent) {
      opacity = _enterFadeAnim.value.clamp(0.0, 1.0);
      translateY = _enterSlideAnim.value;
    } else if (isPrevious) {
      opacity = _exitFadeAnim.value.clamp(0.0, 1.0);
      translateY = 0.0;
    } else {
      opacity = 0.0;
      translateY = 0.0;
    }

    // Pertahankan struktur tree konstan agar RepaintBoundary & halaman tujuan tidak reparent saat animasi selesai.
    return IgnorePointer(
      ignoring: !isCurrent || activeTransition,
      child: Opacity(
        opacity: opacity,
        child: Transform.translate(
          offset: Offset(0, translateY),
          child: RepaintBoundary(
            child: ColoredBox(
              color: bgColor,
              child: child,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bgColor = Theme.of(context).scaffoldBackgroundColor;

    return PopScope(
      canPop: selectedIndex == 0 && _tabHistory.length <= 1,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && selectedIndex != 0) {
          _handleChildBackNavigation();
        }
      },
      child: Scaffold(
        backgroundColor: bgColor,
        extendBody: true,
        body: ColoredBox(
          color: bgColor,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ClipRect(
                child: AnimatedBuilder(
                  animation: _transitionCtrl,
                  builder: (context, _) {
                    final bool activeTransition = _isAnimating &&
                        _previousIndex != null &&
                        _previousIndex != selectedIndex;
                    // Render halaman tujuan (selectedIndex) paling akhir di Stack agar selalu DI ATAS
                    // halaman keluar (_previousIndex), mencegah tab Materi menimpa sapaan Dashboard.
                    final List<int> orderedIndices = <int>[
                      for (int i = 0; i < _pages.length; i++)
                        if (i != selectedIndex && i != _previousIndex) i,
                      if (activeTransition && _previousIndex != null)
                        _previousIndex!,
                      selectedIndex,
                    ];

                    return Stack(
                      fit: StackFit.expand,
                      children: orderedIndices.map((index) {
                        final page = _pages[index];
                        if (page == null && index != selectedIndex) {
                          return SizedBox.shrink(
                            key: ValueKey<String>('home_tab_slot_$index'),
                          );
                        }

                        final resolvedPage = _pageAt(index);
                        final bool isCurrent = index == selectedIndex;
                        final bool isPrevious =
                            activeTransition && index == _previousIndex;
                        final bool isVisible = isCurrent || isPrevious;

                        return Offstage(
                          key: ValueKey<String>('home_tab_slot_$index'),
                          offstage: !isVisible,
                          child: TickerMode(
                            enabled: isVisible,
                            child: _buildTransitionedPage(
                              child: resolvedPage,
                              bgColor: bgColor,
                              isCurrent: isCurrent,
                              isPrevious: isPrevious,
                              activeTransition: activeTransition,
                            ),
                          ),
                        );
                      }).toList(),
                    );
                  },
                ),
              ),
              Positioned(
                left: 16,
                bottom: 88.0 + MediaQuery.paddingOf(context).bottom,
                child: MotionPressable(
                  child: Material(
                    color: Colors.transparent,
                    elevation: 6,
                    shadowColor: const Color(0xFF245C3A).withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(28),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(28),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const AiAgentPage(),
                          ),
                        );
                      },
                      child: Ink(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF2E7D32), Color(0xFF245C3A)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(28),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.22),
                            width: 1,
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.auto_awesome_rounded,
                              color: Colors.white,
                              size: 19,
                            ),
                            SizedBox(width: 7),
                            Text(
                              'Tanya AI',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: BottomNav(
          selectedIndex: selectedIndex,
          onChanged: changePage,
        ),
      ),
    );
  }
}