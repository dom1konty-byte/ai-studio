import 'package:material_ui/material_ui.dart';

import '../state/app_controller.dart';
import '../state/cover_service.dart';

/// Список найденных в Steam игр: название + маленькая картинка.
class SteamPickDialog extends StatefulWidget {
  const SteamPickDialog({super.key, required this.controller, required this.query});
  final AppController controller;
  final String query;

  @override
  State<SteamPickDialog> createState() => _SteamPickDialogState();
}

class _SteamPickDialogState extends State<SteamPickDialog> {
  late final Future<List<SteamHit>> _hits = widget.controller.searchCovers(widget.query);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Steam: «${widget.query}»'),
      content: SizedBox(
        width: 460,
        height: 360,
        child: FutureBuilder<List<SteamHit>>(
          future: _hits,
          builder: (ctx, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) return const Center(child: Text('Нет связи со Steam'));
            final list = snap.data ?? const [];
            if (list.isEmpty) return const Center(child: Text('Ничего не найдено'));
            return ListView(children: [
              for (final h in list)
                ListTile(
                  key: ValueKey('hit-${h.id}'),
                  leading: SizedBox(width: 92, height: 43, child: _Tiny(controller: widget.controller, url: h.tinyImage)),
                  title: Text(h.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                  onTap: () => Navigator.pop(context, h),
                ),
            ]);
          },
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена'))],
    );
  }
}

class _Tiny extends StatefulWidget {
  const _Tiny({required this.controller, required this.url});
  final AppController controller;
  final Uri? url;

  @override
  State<_Tiny> createState() => _TinyState();
}

class _TinyState extends State<_Tiny> {
  late final Future<dynamic> _f = widget.url == null ? Future.value(null) : widget.controller.tinyImage(widget.url!);

  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
        future: _f,
        builder: (_, snap) {
          final b = snap.data;
          if (b == null) return const Icon(Icons.image_outlined, color: Colors.white38);
          return Image.memory(b, cacheWidth: 100, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink());
        },
      );
}
