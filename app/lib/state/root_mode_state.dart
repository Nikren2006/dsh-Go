import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../phone/phone_channel.dart';
import 'phone_state.dart' show phoneChannelProvider;

/// Native root-mode state for the on-device session runner.
///
/// Only a real uid 0 probe (Magisk/KernelSU/APatch `su`) reports
/// [RootModeState.available]; PRoot's virtual root is never counted.
class RootModeState {
  const RootModeState({
    this.enabled = false,
    this.available = false,
    this.backend = 'none',
    this.uid,
  });

  final bool enabled;
  final bool available;
  final String backend;
  final int? uid;

  RootModeState copyWith({bool? enabled, bool? available, String? backend, int? uid}) => RootModeState(
    enabled: enabled ?? this.enabled,
    available: available ?? this.available,
    backend: backend ?? this.backend,
    uid: uid ?? this.uid,
  );
}

class RootModeController extends AsyncNotifier<RootModeState> {
  static const prefsKey = 'root_mode.enabled';

  @override
  Future<RootModeState> build() async {
    final prefs = await SharedPreferences.getInstance();
    final wanted = prefs.getBool(prefsKey) ?? false;
    final channel = ref.read(phoneChannelProvider);
    final status = await channel.rootModeStatus();
    final available = status?['available'] == true;
    final backend = status?['backend'] as String? ?? 'none';
    final uid = status?['uid'] as int?;
    final enabled = wanted && available;
    if (enabled) unawaited(channel.setRootForSessions(true));
    return RootModeState(enabled: enabled, available: available, backend: backend, uid: uid);
  }

  Future<bool> setEnabled(bool value) async {
    final current = state.value ?? const RootModeState();
    if (value && !current.available) return false;
    final channel = ref.read(phoneChannelProvider);
    final ok = await channel.setRootForSessions(value);
    if (!ok) return false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(prefsKey, value);
    state = AsyncData(current.copyWith(enabled: value));
    return true;
  }

  Future<void> refresh() async {
    final status = await ref.read(phoneChannelProvider).rootModeStatus();
    final current = state.value ?? const RootModeState();
    state = AsyncData(
      current.copyWith(
        available: status?['available'] == true,
        backend: status?['backend'] as String? ?? 'none',
        uid: status?['uid'] as int?,
      ),
    );
  }
}

final rootModeProvider = AsyncNotifierProvider<RootModeController, RootModeState>(RootModeController.new);
