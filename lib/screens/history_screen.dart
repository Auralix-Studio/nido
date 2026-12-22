import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../widgets/line_chart.dart';
import '../widgets/terminal_widgets.dart';
import 'home_screen.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> with Polling {
  static const _ranges = [1, 6, 24, 168];
  int _range = 2;
  Map<String, dynamic>? _data;
  String? _error;

  @override
  Duration get pollInterval => const Duration(minutes: 1);

  @override
  Future<void> refresh() async {
    final range = _range;
    final result = await ApiService.instance
        .get('/server/history?hours=${_ranges[range]}');
    if (!mounted || range != _range) return;
    setState(() {
      _error = result.success ? null : result.message;
      if (result.success) _data = Map<String, dynamic>.from(result.data);
    });
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: AppBar(title: const Text('HISTORY'), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          FilterBar(
              options: const ['1 h', '6 h', '24 h', '7 días'],
              selected: _range,
              onSelected: (index) {
                setState(() {
                  _range = index;
                  _data = null;
                });
                refresh();
              }),
          const SizedBox(height: 15),
          if (_error != null) EmptyState('error: $_error'),
          if (data == null && _error == null) const TerminalLoading(),
          if (data != null) ..._charts(data),
        ],
      ),
    );
  }

  List<Widget> _charts(Map<String, dynamic> data) {
    final samples = data['samples'] as List;
    if (samples.isEmpty) {
      return [const EmptyState('aún no hay medidas: se toma una por minuto')];
    }
    List<double?> values(String key) =>
        [for (final s in samples) (s[key] as num?)?.toDouble()];
    Widget chart(String title, List<ChartSeries> series,
            String Function(double) format, {double? maxY}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: LineChart(
              key: ValueKey('$title$_range'),
              title: title,
              times: [for (final s in samples) s['ts'] as int],
              from: data['from'] as int,
              to: data['to'] as int,
              series: series,
              format: format,
              maxY: maxY),
        );
    final first = seriesColor(context, 0), second = seriesColor(context, 1);
    String percent(double v) => '${v.round()}%';
    return [
      chart('CPU', [ChartSeries('CPU', first, values('cpu'))], percent,
          maxY: 100),
      chart('RAM', [ChartSeries('RAM', first, values('mem'))], percent,
          maxY: 100),
      chart('TEMPERATURE', [ChartSeries('TEMP', first, values('temp'))],
          (v) => '${v.round()} °C',
          maxY: 100),
      chart(
          'NETWORK',
          [
            ChartSeries('descarga', first, values('rx')),
            ChartSeries('subida', second, values('tx')),
          ],
          (v) => '${formatBytes(v)}/s'),
    ];
  }
}
