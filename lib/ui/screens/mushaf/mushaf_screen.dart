import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/data/repositories/mushaf_repository.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/screens/mushaf/mushaf_page.dart';
import 'package:material_ui/material_ui.dart';

/// The mushaf reader: a cover followed by the 604 Madani pages, right-to-left.
///
/// Index 0 is the cover; index n is page n. The reader is immersive (system
/// bars hidden) and returns to edge-to-edge on dispose. Presented as a plain
/// temporary screen; the real design is a later phase.
class MushafScreen extends StatefulWidget {
  /// Creates a reader opened at [initialPage] (1..604).
  const MushafScreen({required this.initialPage, super.key});

  /// The page to open first.
  final int initialPage;

  @override
  State<MushafScreen> createState() => _MushafScreenState();
}

class _MushafScreenState extends State<MushafScreen> {
  late final PageController _controller;
  late int _index;

  @override
  void initState() {
    super.initState();
    _index = widget.initialPage.clamp(1, MushafRepository.pageCount);
    _controller = PageController(initialPage: _index);
    unawaited(
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: scheme.surface,
      body: Stack(
        children: [
          // RTL + reverse:false puts page 1 on the right and advances left, the
          // way a paper mushaf is read.
          Directionality(
            textDirection: TextDirection.rtl,
            child: PageView.builder(
              controller: _controller,
              itemCount: MushafRepository.pageCount + 1,
              onPageChanged: (value) => setState(() => _index = value),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return _MushafCover(
                    onOpen: () => unawaited(
                      _controller.animateToPage(
                        1,
                        duration: const Duration(milliseconds: 350),
                        curve: Curves.easeOutCubic,
                      ),
                    ),
                  );
                }
                return MushafPage(pageNumber: index);
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: EdgeInsets.all(8.r),
              child: Row(
                children: [
                  Material(
                    color: scheme.surfaceContainerHighest.withValues(
                      alpha: 0.9,
                    ),
                    shape: const CircleBorder(),
                    child: const BackButton(),
                  ),
                  const Spacer(),
                  if (_index > 0)
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 12.w,
                        vertical: 6.h,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest.withValues(
                          alpha: 0.9,
                        ),
                        borderRadius: BorderRadius.circular(20.r),
                      ),
                      child: Text(
                        l10n.mushafPage(_index),
                        style: TextStyle(
                          fontSize: 12.sp,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The mushaf cover (index 0), shown to the right of page 1.
class _MushafCover extends StatelessWidget {
  const _MushafCover({required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surface,
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(32.r),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.menu_book_outlined,
                size: 64.r,
                color: scheme.tertiary,
              ),
              SizedBox(height: 20.h),
              Text(
                l10n.mushafCoverTitle,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(height: 8.h),
              Text(
                l10n.mushafCoverHint,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.sp,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              SizedBox(height: 24.h),
              FilledButton(
                onPressed: onOpen,
                child: Text(l10n.mushafCoverOpen),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
