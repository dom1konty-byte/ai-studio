import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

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
      return const EmptyState(message: 'Избранное пусто');
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Align(alignment: Alignment.centerLeft, child: PlayButtons(tracks: tracks)),
        ),
        Expanded(child: TrackList(tracks: tracks)),
      ],
    );
  }
}
