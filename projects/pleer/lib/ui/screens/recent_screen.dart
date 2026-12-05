import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/library.dart';
import '../../state/recent.dart';
import '../widgets/glass_panel.dart';
import '../widgets/mini_player.dart';
import '../widgets/states.dart';
import '../widgets/track_list.dart';

/// Недавно игравшие (до 50). «Очистить» в меню.
class RecentScreen extends ConsumerWidget {
  const RecentScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = ref.watch(libraryProvider).repository.byIds(ref.watch(recentProvider));
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Назад',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Symbols.arrow_back_rounded, weight: 300),
                      ),
                      const Expanded(child: Text('Недавнее', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600))),
                      PopupMenuButton<String>(
                        tooltip: 'Меню',
                        icon: const Icon(Symbols.more_vert_rounded, weight: 300),
                        onSelected: (_) => ref.read(recentProvider.notifier).clear(),
                        itemBuilder: (context) => [
                          PopupMenuItem(value: 'clear', enabled: tracks.isNotEmpty, child: const Text('Очистить')),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: GlassPanel(
                      child: tracks.isEmpty
                          ? const EmptyState(message: 'Пока ничего не играло', icon: Symbols.history_rounded)
                          : TrackList(tracks: tracks),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const MiniPlayer(),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
