import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../providers.dart';
import '../../ui/format.dart';
import '../../ui/motion.dart';
import '../../ui/widgets.dart';
import 'dashboard_widgets.dart';
import 'plant_carousel.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statusAsync = ref.watch(deviceStatusProvider);
    final online = ref.watch(isOnlineProvider);
    final now = ref.watch(clockProvider).value ?? DateTime.now();
    final status = statusAsync.value;

    final subtitle = switch (status) {
      null when statusAsync.isLoading => 'Connecting…',
      null => 'Waiting for the device',
      DeviceStatus s when online => 'Live · updated ${timeAgo(s.updatedAt, now: now)}',
      DeviceStatus s => 'Offline · last seen ${timeAgo(s.updatedAt, now: now)}',
    };

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: statusAsync.when(
          skipLoadingOnReload: true,
          loading: () => const Center(child: CircularProgressIndicator.adaptive()),
          error: (e, _) => ErrorView(
            error: e,
            onRetry: () => ref.invalidate(deviceStatusProvider),
          ),
          data: (status) => RefreshIndicator.adaptive(
            onRefresh: () async {
              refreshAll(ref);
              await Future<void>.delayed(const Duration(milliseconds: 600));
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                PageBody(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Header(online: online, subtitle: subtitle),
                      const SizedBox(height: 16),
                      _Content(status: status, online: online),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.online, required this.subtitle});

  final bool online;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(child: Text('Plant Guard', style: text.headlineMedium)),
          Flexible(child: OnlineDot(online: online, label: subtitle, pill: true)),
        ],
      ),
    );
  }
}

class _Content extends StatelessWidget {
  const _Content({required this.status, required this.online});

  final DeviceStatus? status;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final s = status;
    // "No data" and "offline" are explained by the plant card itself,
    // so only problems that need a hands-on fix get a banner.
    final banners = <Widget>[
      if (s != null && s.fault)
        const AlertBanner(
          icon: Icons.error_outline,
          error: true,
          title: 'Watering stopped: soil stayed dry',
          message: 'Check that the soil sensor is in the pot and the tube is attached, '
              'then tap Reset fault below.',
        ),
      if (s != null && s.waterOk == false)
        const AlertBanner(
          icon: Icons.water_drop_outlined,
          error: true,
          title: 'Tank is low',
          message: 'Refill the tank. Watering is paused until then.',
        ),
    ];

    return LayoutBuilder(builder: (context, constraints) {
      final twoColumns = constraints.maxWidth >= 720;
      const gap = SizedBox(height: 14);
      var i = 0;
      Widget enter(Widget w) => FadeSlideIn(index: i++, child: w);

      final left = [
        if (s?.hasSoil2 ?? false)
          enter(PlantCarousel(status: s, online: online))
        else
          enter(PlantHeroCard(status: s, online: online)),
        gap,
        enter(StatsGrid(status: s)),
      ];
      final right = [
        enter(ControlsCard(status: s, online: online)),
        gap,
        enter(const RecentEventsCard()),
      ];

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AnimatedSize(
            duration: Motion.medium,
            curve: Motion.curve,
            alignment: Alignment.topCenter,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final b in banners) ...[b, const SizedBox(height: 12)]],
            ),
          ),
          if (twoColumns)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Column(children: left)),
                const SizedBox(width: 16),
                Expanded(child: Column(children: right)),
              ],
            )
          else ...[
            ...left,
            gap,
            ...right,
          ],
        ],
      );
    });
  }
}
