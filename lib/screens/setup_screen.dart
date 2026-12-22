import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../services/app_lock.dart';
import '../services/terminal_messenger.dart';
import '../services/wol_service.dart';
import '../widgets/terminal_widgets.dart';

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _ipController = TextEditingController();
  final _portController = TextEditingController();
  final _remoteController = TextEditingController();
  final _macController = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final api = ApiService.instance;
    _ipController.text = api.ip ?? '';
    _portController.text = api.port.toString();
    _remoteController.text = api.remoteHost ?? '';
    _macController.text = api.mac ?? '';
  }

  @override
  void dispose() {
    _ipController.dispose();
    _portController.dispose();
    _remoteController.dispose();
    _macController.dispose();
    super.dispose();
  }

  Future<void> _discover() async {
    setState(() => _busy = true);
    final found = await ApiService.instance.discoverServer();
    if (!mounted) return;
    setState(() => _busy = false);
    if (found == null) {
      TerminalMessenger.show(context, 'SERVER_NOT_FOUND_ON_LAN', isError: true);
      return;
    }
    _ipController.text = found.ip;
    _portController.text = found.port.toString();
    TerminalMessenger.show(context, 'SERVER_FOUND: ${found.ip}',
        isSuccess: true);
  }

  Future<void> _save() async {
    final ip = _ipController.text.trim();
    final port = int.tryParse(_portController.text.trim()) ??
        ApiService.defaultPort;
    final remote = _remoteController.text
        .trim()
        .replaceFirst(RegExp(r'^https?://'), '')
        .replaceFirst(RegExp(r'/+$'), '');
    final mac = _macController.text.trim();
    if (ip.isEmpty && remote.isEmpty) return;
    if (mac.isNotEmpty && WolService.parseMac(mac) == null) {
      TerminalMessenger.show(context, 'INVALID_MAC: usa AA:BB:CC:DD:EE:FF',
          isError: true);
      return;
    }
    setState(() => _busy = true);
    await ApiService.instance.configure(ip, port, remote: remote);
    await ApiService.instance.saveMac(mac);
    final reachable = await ApiService.instance.isServerReachable();
    if (!mounted) return;
    setState(() => _busy = false);
    TerminalMessenger.show(
      context,
      reachable ? 'CONNECTION_SUCCESS' : 'CONNECTION_FAILED',
      isSuccess: reachable,
      isError: !reachable,
    );
    if (reachable) Navigator.pop(context);
  }

  Future<void> _setLock(bool on) async {
    if (on && !await AppLock.instance.isAvailable()) {
      if (mounted) {
        TerminalMessenger.show(
            context, 'Configura antes huella o PIN en el móvil',
            isError: true);
      }
      return;
    }
    final done = await AppLock.instance.setEnabled(on);
    if (!mounted) return;
    setState(() {});
    if (!done) {
      TerminalMessenger.show(context, 'NOT_VERIFIED', isError: true);
    }
  }

  Future<void> _forgetCertificate() async {
    final ok = await confirmAction(context,
        title: 'FORGET_CERTIFICATE?',
        message:
            'Hazlo solo si has reinstalado el servidor. La app confiará en el próximo certificado que vea al iniciar sesión.',
        confirmLabel: 'FORGET',
        danger: true);
    if (!ok) return;
    await ApiService.instance.forgetCertificate();
    if (mounted) setState(() {});
  }

  Future<void> _reset() async {
    final ok = await confirmAction(context,
        title: 'RESET_ALL_CONFIG?',
        message: 'Se borrará la IP, el puerto y la sesión guardados en esta app.',
        confirmLabel: 'RESET',
        danger: true);
    if (!ok) return;
    await ApiService.instance.resetApp();
    if (!mounted) return;
    setState(() {});
    _ipController.text = ApiService.defaultIp;
    _remoteController.text = ApiService.defaultRemote;
    _macController.clear();
    _portController.text = ApiService.defaultPort.toString();
    TerminalMessenger.show(context, 'APP_CONFIG_CLEARED', isSuccess: true);
  }

  @override
  Widget build(BuildContext context) {
    final certificate = ApiService.instance.pinnedCertificate;
    return Scaffold(
      appBar: AppBar(title: const Text('ENV_CONFIG'), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.all(30),
        children: [
          OutlinedButton.icon(
            onPressed: _busy ? null : _discover,
            icon: const Icon(Icons.wifi_find, size: 16),
            label: const Text('discover_server()'),
          ),
          const SizedBox(height: 25),
          _field('SERVER_IP', _ipController, '192.168.1.6'),
          const SizedBox(height: 15),
          _field('PORT', _portController, '8443'),
          const SizedBox(height: 15),
          _field('REMOTE_HOST (fuera de casa)', _remoteController,
              'nido.aurx.pro'),
          const SizedBox(height: 15),
          _field('SERVER_MAC (para encenderlo por la red)', _macController,
              'AA:BB:CC:DD:EE:FF'),
          if (certificate != null) ...[
            const SizedBox(height: 15),
            InfoRow('CERTIFICATE', '${certificate.substring(0, 16)}…',
                icon: Icons.verified_user_outlined),
            TextButton(
              onPressed: _busy ? null : _forgetCertificate,
              child: const Text('forget_certificate()',
                  style: TextStyle(fontSize: 11)),
            ),
          ],
          const SizedBox(height: 15),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: AppLock.instance.enabled,
            onChanged: _busy ? null : _setLock,
            title: const Text('APP_LOCK',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
            subtitle: const Text('Pedir huella o rostro al abrir la app',
                style: TextStyle(fontSize: 10)),
          ),
          const SizedBox(height: 25),
          OutlinedButton(
            onPressed: _busy ? null : _save,
            child: _busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('apply_changes()'),
          ),
          const SizedBox(height: 20),
          TextButton.icon(
            onPressed: _busy ? null : _reset,
            icon: const Icon(Icons.delete_forever,
                size: 16, color: Colors.redAccent),
            label: const Text('factory_reset()',
                style: TextStyle(color: Colors.redAccent, fontSize: 12)),
          ),
        ],
      ),
    );
  }

  Widget _field(String label, TextEditingController controller, String hint) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: InputDecoration(
              hintText: hint, border: const OutlineInputBorder()),
        ),
      ],
    );
  }
}
