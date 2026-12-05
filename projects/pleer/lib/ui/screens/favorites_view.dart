import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/favorites.dart';
import '../../state/library.dart';
import '../widgets/glass_panel.dart';
import '../widgets/play_buttons.dart';
import '../widgets/states.dart';
import '../widgets/track_list.dart';

/// Вкладка «Избранное».
class FavoritesView extends ConsumerWidget {
  const FavoritesView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = ref.watch(libraryProvider).repository.byIds(ref.watch(favoritesProvider));
    return Column(
      children: [
        PlayButtons(tracks: tracks),
        const SizedBox(height: 16),
        Expanded(
          child: GlassPanel(
            child: tracks.isEmpty
                ? const EmptyState(message: 'Избранное пусто. Нажми ♡ в плеере', icon: Symbols.favorite_rounded)
                : TrackList(tracks: tracks),
          ),
        ),
      ],
    );
  }
}
