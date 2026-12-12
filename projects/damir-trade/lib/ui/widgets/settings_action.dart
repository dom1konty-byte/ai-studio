import 'package:material_ui/material_ui.dart';

import '../../state/app_deps.dart';
import '../settings/settings_screen.dart';
import 'v3.dart';

/// Круглая шестерёнка в шапке -> Настройки.
class SettingsAction extends StatelessWidget {
  const SettingsAction({super.key, required this.deps});
  final AppDeps deps;

  @override
  Widget build(BuildContext context) => RoundHeaderButton(
    tooltip: 'Настройки',
    icon: Icons.settings_outlined,
    onPressed: () => Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => SettingsScreen(deps: deps))),
  );
}
