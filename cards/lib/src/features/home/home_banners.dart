import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../design/cards_tokens.dart';
import '../../shared/cards_scope.dart';
import '../../shared/column_bleed.dart';
import '../esim/esim_entry.dart';
import '../temp_mail/temp_mail_entry.dart';
import '../temp_mail/temp_mail_model.dart';
import 'same_height.dart';

/// The shelf's banners (eSIMs, the temp mail) in one slot, so two of them
/// never stack into a wall of colour that pushes the shelf off the screen.
///
/// On a phone they are one row swiped a banner at a time, the next one
/// peeking in at the edge and a pair of dots under them: the height of one.
/// Where there is width for both (a tablet, the iPhone Duo open, a desktop)
/// they stand side by side, the same height. One alone is as it always was.
///
/// The eSIM banner leads, unless the customer has a temp mail box open: that
/// is the errand of the moment, a code may be waiting on it, so its banner
/// comes first and the row slides back to it.
class HomeBanners extends StatefulWidget {
  const HomeBanners({super.key});

  /// Where the banners stand side by side rather than in a row to swipe.
  static const double sideBySide = 600;

  /// How much of the next banner shows at the row's edge.
  static const double peek = 28;

  @override
  State<HomeBanners> createState() => _HomeBannersState();
}

class _HomeBannersState extends State<HomeBanners> {
  final _row = ScrollController();
  bool _started = false;
  Object? _leader;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      // The eSIM banner shows only once the relay says eSIMs are on sale, so
      // the shelf is asked for here, before there is a banner to ask.
      final esim = CardsScope.of(context).esim;
      if (!esim.shelf.value.available) {
        esim.loadShelf();
      }
    }
  }

  @override
  void dispose() {
    _row.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = CardsScope.of(context);
    final mail = scope.tempMail;
    return ListenableBuilder(
      listenable: Listenable.merge([scope.esim.shelf, mail]),
      builder: (context, _) {
        const esim = KeyedSubtree(key: ValueKey('esim'), child: EsimEntry());
        const box = KeyedSubtree(key: ValueKey('mail'), child: TempMailEntry());
        final mailLeads = mail.stage == TempMailStage.live;
        final banners = <Widget>[
          if (scope.esim.shelf.value.available) esim,
          if (mail.available) box,
        ];
        if (mailLeads && banners.length == 2) {
          banners
            ..clear()
            ..addAll([box, esim]);
        }
        if (banners.isEmpty) {
          return const SizedBox.shrink();
        }
        _follow(banners.first.key);
        const inset = EdgeInsets.fromLTRB(
          CardsSpace.gutter,
          CardsSpace.xl,
          CardsSpace.gutter,
          0,
        );
        if (banners.length == 1) {
          return Padding(padding: inset, child: banners.single);
        }
        return LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= HomeBanners.sideBySide) {
              return Padding(
                padding: inset,
                child: SameHeight(
                  width:
                      (constraints.maxWidth -
                          CardsSpace.gutter * 2 -
                          CardsSpace.md) /
                      2,
                  gap: CardsSpace.md,
                  children: banners,
                ),
              );
            }
            return Padding(
              padding: const EdgeInsets.only(top: CardsSpace.xl),
              child: _Row(
                controller: _row,
                width: constraints.maxWidth,
                banners: banners,
              ),
            );
          },
        );
      },
    );
  }

  /// A new leader (a box just opened, a code come) is brought into view.
  void _follow(Key? leader) {
    final before = _leader;
    _leader = leader;
    if (before == null || before == leader) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _row.hasClients && _row.offset > 0) {
        _row.animateTo(
          0,
          duration: CardsMotion.standard,
          curve: CardsMotion.curve,
        );
      }
    });
  }
}

/// The banners in a row swiped one at a time, the next peeking in.
class _Row extends StatelessWidget {
  const _Row({
    required this.controller,
    required this.width,
    required this.banners,
  });

  final ScrollController controller;
  final double width;
  final List<Widget> banners;

  @override
  Widget build(BuildContext context) {
    final banner = width - CardsSpace.gutter * 2 - HomeBanners.peek;
    final step = banner + CardsSpace.md;
    return Column(
      children: [
        // On the iPhone Duo the row runs on under the side column.
        ColumnBleed(
          builder: (extra) => SingleChildScrollView(
            controller: controller,
            scrollDirection: Axis.horizontal,
            physics: _OneAtATime(step: step),
            padding:
                const EdgeInsets.symmetric(horizontal: CardsSpace.gutter) +
                extra,
            child: SameHeight(
              width: banner,
              gap: CardsSpace.md,
              children: banners,
            ),
          ),
        ),
        const SizedBox(height: CardsSpace.md),
        _Dots(controller: controller, step: step, count: banners.length),
      ],
    );
  }
}

/// Settles on a banner, never between two: [step] apart, the last one where
/// the row ends.
class _OneAtATime extends ScrollPhysics {
  const _OneAtATime({required this.step, super.parent});

  final double step;

  @override
  _OneAtATime applyTo(ScrollPhysics? ancestor) =>
      _OneAtATime(step: step, parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if (position.outOfRange) {
      return super.createBallisticSimulation(position, velocity);
    }
    final tolerance = toleranceFor(position);
    var page = position.pixels / step;
    if (velocity.abs() > tolerance.velocity) {
      page = velocity > 0 ? page.floorToDouble() + 1 : page.ceilToDouble() - 1;
    }
    final target = (page.roundToDouble() * step).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((target - position.pixels).abs() < tolerance.distance) {
      return null;
    }
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target,
      velocity,
      tolerance: tolerance,
    );
  }

  @override
  bool get allowImplicitScrolling => false;
}

/// Which banner shows: the one in view drawn long, the others as dots.
/// Repainted alone as the row moves.
class _Dots extends StatelessWidget {
  const _Dots({
    required this.controller,
    required this.step,
    required this.count,
  });

  final ScrollController controller;
  final double step;
  final int count;

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        // Before its first layout the row has no extent to read.
        final at =
            controller.hasClients && controller.position.hasContentDimensions
            ? controller.offset >= controller.position.maxScrollExtent - 1
                  ? count - 1
                  : (controller.offset / step).round()
            : 0;
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < count; i++)
              AnimatedContainer(
                duration: CardsMotion.fast,
                curve: CardsMotion.curve,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == math.min(at, count - 1) ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: ink.withValues(
                    alpha: i == math.min(at, count - 1) ? 0.7 : 0.2,
                  ),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
          ],
        );
      },
    );
  }
}
