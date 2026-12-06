import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../state/favorites.dart';
import '../../state/library.dart';
import '../widgets/play_buttons.dart';
import '../widgets/states.dart';
import '../widgets/track_list.dart';

/// Вкладка «Избранное».
class FavoritesView extends ConsumerWidget {
  const FavoritesView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = ref.watch(libraryProvider).repository.byIds(ref.watch(favoritesProvider));
    if (tracks.isEmpty) {
      return const EmptyState(message: 'ИЗБРАННОЕ ПУСТО', lit: {7, 10, 13, 16, 20, 21, 26, 27});
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('ИЗБРАННОЕ', style: mono(size: 13, weight: 500, letterSpacing: 13 * 0.08)),
              const SizedBox(height: 16),
              PlayButtons(tracks: tracks),
            ],
          ),
        ),
        Expanded(child: TrackList(tracks: tracks)),
      ],
    );
  }
}
