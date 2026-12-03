import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../platform/game_scan.dart';
import '../state/app_controller.dart';
import 'theme.dart';

/// Результат окна: null = закрыто, manual = «Указать вручную».
enum FoundGamesResult { manual }

Future<FoundGamesResult?> showFoundGames(BuildContext context, AppController c) =>
    showDialog<FoundGamesResult>(context: context, builder: (_) => FoundGamesDialog(controller: c));

/// Окно «Найденные игры»: Steam и Epic, галочки, обложки.
class FoundGamesDialog extends StatefulWidget {
  const FoundGamesDialog({super.key, required this.controller});
  final AppController controller;

  @override
  State<FoundGamesDialog> createState() => _FoundGamesDialogState();
}

class _FoundGamesDialogState extends State<FoundGamesDialog> {
  List<FoundGame>? _games;
  final _selected = <String>{};
  bool _adding = false;

  AppController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    // Заранее ищем установленные программы: новым играм добавляется Discord.
    unawaited(c.installedApps());
    _load();
  }

  Future<void> _load() async {
    setState(() => _games = null);
    final list = await c.scanGames();
    if (!mounted) return;
    final keys = list.map((g) => g.key).toSet();
    setState(() {
      _games = list;
      _selected.removeWhere((k) => !keys.contains(k));
    });
  }

  bool _canPick(FoundGame g, Set<String> added) => !added.contains(g.key);

  void _toggleAll(List<FoundGame> list, Set<String> added) {
    final pick = [for (final g in list) if (_canPick(g, added)) g.key];
    setState(() {
      if (pick.every(_selected.contains)) {
        _selected.removeAll(pick);
      } else {
        _selected.addAll(pick);
      }
    });
  }

  Future<void> _add(List<FoundGame> list) async {
    setState(() => _adding = true);
    final chosen = [for (final g in list) if (_selected.contains(g.key)) g];
    try {
      final added = await c.addFoundGames(chosen);
      c.showInfo(added.isEmpty ? 'Новых игр не добавлено' : 'Добавлено игр: ${added.length}');
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      c.showInfo('Не удалось добавить игры: $e');
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  void dispose() {
    c.clearPreviews();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: c, builder: (context, _) => _content(context));

  Widget _content(BuildContext context) {
    final games = _games;
    final added = c.addedGameKeys();
    final n = _selected.length;
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 560),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Expanded(
                child: Text('Найденные игры', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
              ),
              if (games != null && games.any((g) => _canPick(g, added)))
                TextButton(
                  key: const Key('found-select-all'),
                  onPressed: _adding ? null : () => _toggleAll(games, added),
                  child: const Text('Выбрать все'),
                ),
              TextButton.icon(
                key: const Key('found-refresh'),
                onPressed: games == null || _adding ? null : _load,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Обновить список'),
              ),
            ]),
            const SizedBox(height: 8),
            Expanded(child: _body(games, added)),
            const SizedBox(height: 8),
            Row(children: [
              Flexible(
                child: TextButton(
                  key: const Key('found-manual'),
                  onPressed: _adding ? null : () => Navigator.of(context).pop(FoundGamesResult.manual),
                  child: const Text('Нет в списке? Указать вручную',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12)),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(onPressed: _adding ? null : () => Navigator.of(context).pop(), child: const Text('Закрыть')),
              const SizedBox(width: 8),
              FilledButton(
                key: const Key('found-add'),
                onPressed: n == 0 || _adding || games == null ? null : () => _add(games),
                child: Text('Добавить выбранные ($n)'),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _body(List<FoundGame>? games, Set<String> added) {
    if (games == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (games.isEmpty) {
      return const Center(
        child: Text('Установленные игры Steam и Epic не найдены.\nМожно указать игру вручную.',
            textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
      );
    }
    return ListView.builder(
      itemCount: games.length,
      itemExtent: 88,
      itemBuilder: (context, i) {
        final g = games[i];
        final isAdded = added.contains(g.key);
        final on = _selected.contains(g.key);
        return Opacity(
          opacity: isAdded ? 0.5 : 1,
          child: InkWell(
            key: ValueKey('found-${g.key}'),
            borderRadius: BorderRadius.circular(8),
            onTap: isAdded || _adding
                ? null
                : () => setState(() => on ? _selected.remove(g.key) : _selected.add(g.key)),
            child: Row(children: [
              Checkbox(
                value: isAdded || on,
                onChanged: isAdded || _adding
                    ? null
                    : (v) => setState(() => v == true ? _selected.add(g.key) : _selected.remove(g.key)),
              ),
              _CoverBox(key: ValueKey('cover-${g.key}'), controller: c, game: g),
              const SizedBox(width: 12),
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(g.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(
                    '${g.source == GameSource.steam ? 'Steam' : 'Epic'}${isAdded ? ' · уже добавлена' : ''}',
                    style: const TextStyle(fontSize: 12, color: Colors.white70),
                  ),
                ]),
              ),
            ]),
          ),
        );
      },
    );
  }
}

/// Обложка 48×72: грузится в фоне, пока нет — тёмная заглушка.
class _CoverBox extends StatefulWidget {
  const _CoverBox({super.key, required this.controller, required this.game});
  final AppController controller;
  final FoundGame game;

  @override
  State<_CoverBox> createState() => _CoverBoxState();
}

class _CoverBoxState extends State<_CoverBox> {
  late final Future<Uint8List?> _f = widget.controller.previewCover(widget.game);

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        width: 48,
        height: 72,
        child: FutureBuilder<Uint8List?>(
          future: _f,
          builder: (context, snap) {
            final b = snap.data;
            if (b == null) return const ColoredBox(color: panelColor, child: Icon(Icons.sports_esports, color: Colors.white24));
            return Image.memory(b, fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: 96,
                errorBuilder: (_, _, _) => const ColoredBox(color: panelColor));
          },
        ),
      ),
    );
  }
}
