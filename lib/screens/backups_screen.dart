import 'package:flutter/material.dart';
import '../core/theme/app_colors.dart';
import '../services/api_service.dart';
import '../services/terminal_messenger.dart';
import '../widgets/terminal_widgets.dart';
import 'home_screen.dart';

class BackupsScreen extends StatefulWidget {
  const BackupsScreen({super.key});

  @override
  State<BackupsScreen> createState() => _BackupsScreenState();
}

class _BackupsScreenState extends State<BackupsScreen> with Polling {
  Map<String, dynamic>? _data;
  String? _error;

  @override
  Duration get pollInterval => const Duration(seconds: 5);

  @override
  Future<void> refresh() async {
    final result = await ApiService.instance.get('/backups');
    if (!mounted) return;
    setState(() {
      _error = result.success ? null : result.message;
      if (result.success) _data = Map<String, dynamic>.from(result.data);
    });
  }

  Future<void> _run() async {
    final result = await ApiService.instance.post('/backups/run');
    if (!mounted) return;
    TerminalMessenger.show(
        context, result.success ? 'BACKUP_STARTED' : 'ERR: ${result.message}',
        isSuccess: result.success, isError: !result.success);
    refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('BACKUPS'), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (_error != null) EmptyState('error: $_error'),
          if (_data == null && _error == null) const TerminalLoading(),
          if (_data case final data?) ..._content(data),
        ],
      ),
    );
  }

  List<Widget> _content(Map<String, dynamic> data) {
    if (data['enabled'] != true) {
      return [
        const EmptyState('copias sin configurar'),
        const Text(
            'Indica backup.sources y backup.destination en el config.yaml del servidor y reinícialo. Por seguridad, las carpetas no se pueden elegir desde la app.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12)),
      ];
    }
    final last = data['last'] as Map?;
    final running = data['running'] == true;
    final files = data['files'] as List;
    return [
      if (last != null) ...[
        if (last['ok'] == true)
          Panel(
            child: InfoRow('LAST_BACKUP_OK', formatAgo(last['ts'] as num?),
                icon: Icons.check_circle_outline),
          )
        else
          TerminalMessenger.inlineBanner('LAST_BACKUP_FAILED',
              '${last['message']} · ${formatAgo(last['ts'] as num?)}',
              isError: true),
        const SizedBox(height: 12),
      ],
      Panel(
        child: Column(children: [
          InfoRow('SOURCES', (data['sources'] as List).join(', '),
              icon: Icons.folder_outlined),
          InfoRow('DESTINATION', '${data['destination']}',
              icon: Icons.save_outlined),
          InfoRow('EVERY_DAY', '${data['time']}', icon: Icons.schedule),
          InfoRow('KEEP', '${data['keep']}', icon: Icons.history),
        ]),
      ),
      const SizedBox(height: 12),
      OutlinedButton(
          onPressed: running ? null : _run,
          child: Text(running ? 'backup_running...' : 'run_backup()')),
      const SizedBox(height: 20),
      const SectionTitle('FILES'),
      if (files.isEmpty) const EmptyState('todavía no hay copias'),
      for (final file in files)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Panel(
            child: Row(children: [
              Expanded(
                  child: Text('${file['name']}',
                      style: const TextStyle(fontSize: 11))),
              Text(formatBytes(file['size'] as num?),
                  style:
                      const TextStyle(fontSize: 11, color: AppColors.comment)),
            ]),
          ),
        ),
    ];
  }
}
