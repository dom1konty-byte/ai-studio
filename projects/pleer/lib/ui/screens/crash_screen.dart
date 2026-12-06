import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../data/crash_log.dart';
import '../routes.dart';
import '../widgets/collection_header.dart';
import '../widgets/states.dart';

/// Отчёт о сбое: текст можно выделить, скопировать или очистить.
class CrashScreen extends ConsumerWidget {
  const CrashScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = ref.watch(crashLogTextProvider).value ?? '';
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const BackBar(),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Align(alignment: Alignment.centerLeft, child: ScreenHeader(title: 'Отчёт о сбое')),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: SelectableText(text.isEmpty ? 'Сбоев нет.' : text, style: txt(size: 12, height: 1.4)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: text.isEmpty
                          ? null
                          : () async {
                              await Clipboard.setData(ClipboardData(text: text));
                              if (context.mounted) showInfo(context, 'Скопировано');
                            },
                      child: const Text('Скопировать'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: text.isEmpty
                          ? null
                          : () async {
                              await crashLog.clear();
                              ref.invalidate(crashLogTextProvider);
                            },
                      child: const Text('Очистить'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
