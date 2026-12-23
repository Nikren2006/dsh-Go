// A plugin's custom view (`custom`): a plugin-owned GUI element drawn by the
// plugin view renderer. Taps inside it go back to the plugin on the `custom`
// surface.

import 'package:dsh_client/dsh_client.dart' show DshGoScope;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../plugins/native/native_model.dart';
import '../../../plugins/native/native_state.dart';
import '../../../plugins/native/native_surface.dart';
import '../../../state/hosts_state.dart';
import '../../common/empty_view.dart';
import '../../chat/dsh_ui/dsh_ui_plugin_controls.dart' show DshUiControlButton;
import '../../theme/app_icons.dart';
import '../view/plugin_view.dart';
import 'native_taps.dart';

/// One custom element, signed: the plugin's name over its view in a glass card.
class NativeCustomView extends ConsumerWidget {
  const NativeCustomView({super.key, required this.custom, this.sessionId});

  final NativeCustom custom;
  final String? sessionId;

  NativeSurfaceKey get surfaceKey => nativeCustomKey(custom, DshGoScope(sessionId: sessionId));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final key = surfaceKey;
    final host = ref.watch(activeHostProvider);
    final state = ref.watch(nativeSurfaceProvider(key));
    final title = ref.watch(nativePluginTitleProvider(custom.package));
    final icon = ref.watch(nativeContributionsProvider.select((c) => c.plugin(custom.package)?.icon));

    final Widget body;
    final editableV2 = state.view is Map && (state.view as Map)['v'] == 2;
    if (state.hasView && (editableV2 || (!state.offline && state.failure == null))) {
      final bridge = ref.watch(nativeBridgeProvider);
      final view = PluginView(
        key: ValueKey((host, key)),
        view: state.view,
        data: state.data,
        clock: ref.watch(nativeClockProvider),
        showTitle: false,
        imageResolver: (src) =>
            src.startsWith('asset:') && bridge != null ? bridge.asset(custom.package, src.substring(6)) : null,
        onAction: state.offline || state.failure != null || bridge == null
            ? null
            : (action) => runNativeTap(
                context,
                ref,
                package: custom.package,
                surface: NativeSurface.custom,
                id: custom.id,
                scope: key.scope,
                action: action.id,
                value: action.args,
                userGesture: action.source != PluginActionSource.change,
                gestureAt: action.gestureAt,
                target: key,
                stillCurrent: () {
                  if (!context.mounted) return false;
                  final current = context.widget;
                  return current is NativeCustomView && current.surfaceKey == key;
                },
              ),
      );
      body = !editableV2
          ? view
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (state.offline || state.failure != null) ...[
                  Text(
                    state.offline ? l10n.plugslotsPanelOffline : nativeIssueText(state.failure!),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  DshUiControlButton(
                    label: l10n.commonRetry,
                    onPressed: () => ref.read(nativeSurfaceProvider(key).notifier).refresh(),
                  ),
                  const SizedBox(height: 12),
                ],
                view,
              ],
            );
    } else if (state.loading) {
      body = const Padding(
        padding: EdgeInsets.symmetric(vertical: 32),
        child: Center(child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))),
      );
    } else {
      body = EmptyView(
        compact: true,
        icon: AppIcons.plugin,
        title: state.offline ? l10n.plugslotsPanelOffline : nativeIssueText(state.failure ?? 'plugin-error'),
        actionLabel: l10n.commonRetry,
        onAction: () => ref.read(nativeSurfaceProvider(key).notifier).refresh(),
      );
    }
    return PluginFrame(pluginName: title, icon: icon, child: body);
  }
}
