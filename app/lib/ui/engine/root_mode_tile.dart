// The Settings toggle for native root mode on the local Android runtime.
// Only shown on Android: real uid 0 via Magisk/KernelSU/APatch `su`.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/root_mode_state.dart';
import '../settings/settings_widgets.dart';

class RootModeSwitchTile extends ConsumerWidget {
  const RootModeSwitchTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(rootModeProvider);
    return state.when(
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
      data: (mode) {
        final subtitle = mode.available
            ? 'Native root available (${mode.backend}); new sessions run as uid 0'
            : 'Native root not detected (no su / uid 0)';
        return SettingsSwitchTile(
          icon: Icons.security,
          title: 'Root mode for sessions',
          subtitle: subtitle,
          value: mode.enabled,
          onChanged: mode.available
              ? (value) => unawaited(ref.read(rootModeProvider.notifier).setEnabled(value))
              : null,
        );
      },
    );
  }
}
