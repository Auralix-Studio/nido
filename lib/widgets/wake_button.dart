import 'package:flutter/material.dart';
import '../core/theme/app_colors.dart';
import '../services/api_service.dart';
import '../services/terminal_messenger.dart';
import '../services/wol_service.dart';

/// Botón para encender el servidor y esperar a que responda.
class WakeButton extends StatefulWidget {
  final VoidCallback onAwake;
  const WakeButton({super.key, required this.onAwake});

  @override
  State<WakeButton> createState() => _WakeButtonState();
}

class _WakeButtonState extends State<WakeButton> {
  static const _maxWait = Duration(minutes: 2);
  bool _waiting = false;

  Future<void> _wake() async {
    final api = ApiService.instance;
    setState(() => _waiting = true);
    final remote = api.remoteWake;
    // Por las dos vías: la app no sabe si está en la WiFi de casa.
    final results = await Future.wait([
      if (api.mac != null) WolService.wake(api.mac!, serverIp: api.ip),
      if (remote != null) WolService.wakeRemote(remote.url, remote.key),
    ]);
    final sent = results.contains(true);
    if (!mounted) return;
    if (!sent) {
      setState(() => _waiting = false);
      TerminalMessenger.show(context, 'WAKE_FAILED: revisa tu conexión',
          isError: true);
      return;
    }
    final clock = Stopwatch()..start();
    while (clock.elapsed < _maxWait) {
      await Future.delayed(const Duration(seconds: 5));
      if (!mounted) return;
      final awake = await api.findServer();
      if (!mounted) return;
      if (awake) {
        setState(() => _waiting = false);
        TerminalMessenger.show(context, 'SERVER_ONLINE', isSuccess: true);
        widget.onAwake();
        return;
      }
    }
    setState(() => _waiting = false);
    TerminalMessenger.show(
        context, 'NO_RESPONSE: revisa Wake-on-LAN en la BIOS y el cable de red',
        isError: true);
  }

  @override
  Widget build(BuildContext context) {
    if (ApiService.instance.mac == null &&
        ApiService.instance.remoteWake == null) {
      return const Text(
          'Para encenderlo desde aquí, guarda su MAC en la configuración de red.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: AppColors.comment));
    }
    return TextButton.icon(
      onPressed: _waiting ? null : _wake,
      icon: _waiting
          ? const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.power_settings_new, size: 16),
      label: Text(_waiting ? 'waking_server...' : 'wake_server()',
          style: const TextStyle(fontSize: 12)),
    );
  }
}
