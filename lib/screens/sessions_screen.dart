import 'package:flutter/material.dart';
import '../core/theme/app_colors.dart';
import '../services/api_service.dart';
import '../services/terminal_messenger.dart';
import '../widgets/terminal_widgets.dart';
import 'home_screen.dart';

class SessionsScreen extends StatefulWidget {
  const SessionsScreen({super.key});

  @override
  State<SessionsScreen> createState() => _SessionsScreenState();
}

class _SessionsScreenState extends State<SessionsScreen> with Polling {
  List? _sessions;
  String? _current;
  String? _error;

  @override
  Duration get pollInterval => const Duration(seconds: 20);

  @override
  Future<void> refresh() async {
    final result = await ApiService.instance.get('/auth/sessions');
    if (!mounted) return;
    setState(() {
      _error = result.success ? null : result.message;
      if (result.success) {
        _sessions = result.data['sessions'] as List;
        _current = result.data['current'] as String?;
      }
    });
  }

  Future<void> _close(Map? session) async {
    final ok = await confirmAction(context,
        title: session == null ? 'CLOSE_OTHERS?' : 'CLOSE_SESSION?',
        message: session == null
            ? 'Todos los demás dispositivos tendrán que volver a poner el PIN.'
            : '${session['device']} tendrá que volver a poner el PIN. Si lo has perdido y alguien puede saber el PIN, cámbialo también.',
        confirmLabel: 'CLOSE',
        danger: true);
    if (!ok) return;
    final api = ApiService.instance;
    final result = session == null
        ? await api.post('/auth/sessions/close-others')
        : await api.delete('/auth/sessions/${session['id']}');
    if (!mounted) return;
    if (!result.success) {
      TerminalMessenger.show(context, 'ERR: ${result.message}', isError: true);
    }
    refresh();
  }

  @override
  Widget build(BuildContext context) {
    final sessions = _sessions;
    return Scaffold(
      appBar: AppBar(title: const Text('SESSIONS'), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_error != null) EmptyState('error: $_error'),
          if (sessions == null && _error == null) const TerminalLoading(),
          for (final s in sessions ?? const [])
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Panel(
                child: Row(children: [
                  Icon(s['remote'] == true ? Icons.public : Icons.wifi,
                      size: 18, color: AppColors.function),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${s['device']}',
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.bold)),
                        Text(
                            '${s['ip']} · ${s['remote'] == true ? 'desde internet' : 'en casa'} · ${formatAgo(s['last_seen'] as num?)}',
                            style: const TextStyle(
                                fontSize: 10, color: AppColors.comment)),
                      ],
                    ),
                  ),
                  if (s['id'] == _current)
                    const TagChip('ESTE', AppColors.function)
                  else
                    IconButton(
                        tooltip: 'Cerrar esta sesión',
                        onPressed: () => _close(s as Map),
                        icon: const Icon(Icons.logout,
                            size: 18, color: Colors.redAccent)),
                ]),
              ),
            ),
          if ((sessions?.length ?? 0) > 1)
            TextButton(
                onPressed: () => _close(null),
                child: const Text('close_others()',
                    style: TextStyle(color: Colors.redAccent, fontSize: 12))),
        ],
      ),
    );
  }
}
