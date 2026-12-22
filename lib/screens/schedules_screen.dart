import 'package:flutter/material.dart';
import '../core/theme/app_colors.dart';
import '../services/api_service.dart';
import '../services/terminal_messenger.dart';
import '../widgets/terminal_widgets.dart';
import 'home_screen.dart';

const _actions = {
  'shutdown': 'Apagar servidor',
  'reboot': 'Reiniciar servidor',
  'block': 'Cortar WiFi',
  'unblock': 'Devolver WiFi',
};
const _weekOrder = [1, 2, 3, 4, 5, 6, 0]; // empieza en lunes
const _dayNames = ['D', 'L', 'M', 'X', 'J', 'V', 'S'];

String _deviceName(Map device) {
  for (final key in ['name', 'hostname', 'vendor', 'mac']) {
    final value = '${device[key] ?? ''}';
    if (value.isNotEmpty) return value;
  }
  return '?';
}

class SchedulesScreen extends StatefulWidget {
  const SchedulesScreen({super.key});

  @override
  State<SchedulesScreen> createState() => _SchedulesScreenState();
}

class _SchedulesScreenState extends State<SchedulesScreen> with Polling {
  Map<String, dynamic>? _data;
  List<Map> _devices = [];
  String? _error;

  @override
  Duration get pollInterval => const Duration(seconds: 30);

  @override
  Future<void> refresh() async {
    final api = ApiService.instance;
    final (result, network) =
        await (api.get('/schedules'), api.get('/network/devices')).wait;
    if (!mounted) return;
    setState(() {
      _error = result.success ? null : result.message;
      if (result.success) _data = Map<String, dynamic>.from(result.data);
      if (network.success) {
        _devices = [for (final d in network.data['devices'] as List) d as Map];
      }
    });
  }

  Future<void> _apply(Future<ApiResult> request) async {
    final result = await request;
    if (!mounted) return;
    if (!result.success) {
      TerminalMessenger.show(context, 'ERR: ${result.message}', isError: true);
    }
    refresh();
  }

  Future<void> _edit([Map? schedule]) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ScheduleSheet(
          schedule: schedule,
          allowPower: _data?['allow_power'] == true,
          canBlock: _data?['can_block'] == true,
          devices: [
            for (final d in _devices)
              if (d['conn'] == 'wifi' || d['mac'] == schedule?['mac']) d
          ]),
    );
    if (saved == true) refresh();
  }

  String _title(Map s) {
    final action = _actions[s['action']] ?? '${s['action']}';
    if ('${s['mac'] ?? ''}'.isEmpty) return action;
    final device =
        _devices.where((d) => d['mac'] == s['mac']).firstOrNull ?? s;
    return '$action: ${_deviceName(device)}';
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final schedules = data?['schedules'] as List? ?? const [];
    return Scaffold(
      appBar: AppBar(title: const Text('SCHEDULES'), centerTitle: true),
      floatingActionButton: data == null
          ? null
          : FloatingActionButton(
              tooltip: 'Nuevo horario',
              onPressed: _edit,
              child: const Icon(Icons.add)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 90),
        children: [
          if (_error != null) EmptyState('error: $_error'),
          if (data == null && _error == null) const TerminalLoading(),
          if (data != null) ...[
            InfoRow('SERVER_TIME', '${data['server_time']}',
                icon: Icons.schedule),
            const SizedBox(height: 10),
            if (schedules.isEmpty) const EmptyState('sin horarios'),
          ],
          for (final s in schedules)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Panel(
                onTap: () => _edit(s),
                child: Row(children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_title(s as Map),
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.bold)),
                        Text(
                            '${s['time']} · ${[
                              for (final d in _weekOrder)
                                if ((s['days'] as List).contains(d)) _dayNames[d]
                            ].join(' ')}'
                            '${'${s['wake_at'] ?? ''}'.isEmpty ? '' : ' · enciende ${s['wake_at']}'}',
                            style: const TextStyle(
                                fontSize: 11, color: AppColors.comment)),
                      ],
                    ),
                  ),
                  Switch(
                      value: s['enabled'] == true,
                      onChanged: (on) => _apply(ApiService.instance
                          .put('/schedules/${s['id']}', {...s, 'enabled': on}))),
                  IconButton(
                      tooltip: 'Borrar horario',
                      onPressed: () => _apply(
                          ApiService.instance.delete('/schedules/${s['id']}')),
                      icon: const Icon(Icons.delete_outline,
                          size: 18, color: Colors.redAccent)),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}

class _ScheduleSheet extends StatefulWidget {
  final Map? schedule;
  final bool allowPower;
  final bool canBlock;
  final List<Map> devices;
  const _ScheduleSheet(
      {this.schedule,
      required this.allowPower,
      required this.canBlock,
      required this.devices});

  @override
  State<_ScheduleSheet> createState() => _ScheduleSheetState();
}

class _ScheduleSheetState extends State<_ScheduleSheet> {
  late final List<String> _options = [
    for (final action in _actions.keys)
      if (action == widget.schedule?['action'] ||
          (action == 'shutdown' || action == 'reboot'
              ? widget.allowPower
              : widget.canBlock && widget.devices.isNotEmpty))
        action
  ];
  late String? _action =
      widget.schedule?['action'] as String? ?? _options.firstOrNull;
  late String? _mac = widget.devices.any((d) => d['mac'] == widget.schedule?['mac'])
      ? widget.schedule!['mac'] as String
      : null;
  late String _time = widget.schedule?['time'] as String? ?? '23:00';
  late String _wakeAt = widget.schedule?['wake_at'] as String? ?? '';
  late final Set<int> _days = {
    ...(widget.schedule?['days'] as List? ?? _weekOrder).cast<int>()
  };
  bool _busy = false;

  bool get _needsDevice => _action == 'block' || _action == 'unblock';

  Future<String?> _pick(String current) async {
    final parts = current.split(':');
    final picked = await showTimePicker(
        context: context,
        initialTime:
            TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1])));
    if (picked == null) return null;
    return '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final id = widget.schedule?['id'];
    final body = <String, dynamic>{
      'action': _action,
      'mac': _needsDevice ? _mac : '',
      'time': _time,
      'days': _days.toList(),
      'wake_at': _action == 'shutdown' ? _wakeAt : '',
      'enabled': widget.schedule?['enabled'] ?? true,
    };
    final api = ApiService.instance;
    final result = id == null
        ? await api.post('/schedules', body)
        : await api.put('/schedules/$id', body);
    if (!mounted) return;
    setState(() => _busy = false);
    if (result.success) {
      Navigator.pop(context, true);
    } else {
      TerminalMessenger.show(context, 'ERR: ${result.message}', isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_action == null) {
      return const Padding(
          padding: EdgeInsets.all(20),
          child: EmptyState(
              'activa allow_power o configura el router para usar horarios'));
    }
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _action,
              decoration: const InputDecoration(labelText: 'ACTION'),
              items: [
                for (final action in _options)
                  DropdownMenuItem(value: action, child: Text(_actions[action]!))
              ],
              onChanged: (value) => setState(() => _action = value),
            ),
            if (_needsDevice)
              DropdownButtonFormField<String>(
                initialValue: _mac,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'DEVICE'),
                items: [
                  for (final d in widget.devices)
                    DropdownMenuItem(
                        value: d['mac'] as String,
                        child: Text(_deviceName(d),
                            overflow: TextOverflow.ellipsis))
                ],
                onChanged: (value) => setState(() => _mac = value),
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('TIME', style: TextStyle(fontSize: 12)),
              trailing: Text(_time, style: const TextStyle(fontSize: 18)),
              onTap: () async {
                final value = await _pick(_time);
                if (value != null && mounted) setState(() => _time = value);
              },
            ),
            Wrap(spacing: 6, children: [
              for (final day in _weekOrder)
                FilterChip(
                    label: Text(_dayNames[day]),
                    showCheckmark: false,
                    selected: _days.contains(day),
                    onSelected: (on) => setState(
                        () => on ? _days.add(day) : _days.remove(day))),
            ]),
            if (_action == 'shutdown')
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _wakeAt.isNotEmpty,
                title: Text(
                    _wakeAt.isEmpty
                        ? 'Encender automáticamente'
                        : 'Encender a las $_wakeAt',
                    style: const TextStyle(fontSize: 13)),
                subtitle: const Text('Usa el reloj interno del equipo',
                    style: TextStyle(fontSize: 10)),
                onChanged: (on) async {
                  final value = on ? await _pick('07:00') : '';
                  if (value != null && mounted) setState(() => _wakeAt = value);
                },
              ),
            const SizedBox(height: 12),
            OutlinedButton(
                onPressed: _busy || _days.isEmpty || (_needsDevice && _mac == null)
                    ? null
                    : _save,
                child: const Text('save_schedule()')),
          ],
        ),
      ),
    );
  }
}
