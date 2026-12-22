import 'dart:math';
import 'package:flutter/material.dart';
import '../core/theme/app_colors.dart';
import 'terminal_widgets.dart';

class ChartSeries {
  final String name;
  final Color color;
  final List<double?> values;
  const ChartSeries(this.name, this.color, this.values);
}

/// Colores de serie validados (daltonismo y contraste) para cada tema.
Color seriesColor(BuildContext context, int index) =>
    Theme.of(context).brightness == Brightness.dark
        ? const [Color(0xFF338CED), Color(0xFFE76624)][index]
        : const [Color(0xFF257DE0), Color(0xFFD9541A)][index];

/// Línea temporal de una medida. Al tocar o arrastrar muestra el valor de ese
/// momento; los huecos (servidor apagado) no se unen.
class LineChart extends StatefulWidget {
  final String title;
  final List<int> times;
  final int from;
  final int to;
  final List<ChartSeries> series;
  final double? maxY;
  final String Function(double) format;
  const LineChart(
      {super.key,
      required this.title,
      required this.times,
      required this.from,
      required this.to,
      required this.series,
      required this.format,
      this.maxY});

  @override
  State<LineChart> createState() => _LineChartState();
}

class _LineChartState extends State<LineChart> {
  int? _selected;

  void _touch(double x, double width) {
    final t = widget.from + (x / width) * (widget.to - widget.from);
    int best = 0;
    for (int i = 1; i < widget.times.length; i++) {
      if ((widget.times[i] - t).abs() < (widget.times[best] - t).abs()) best = i;
    }
    setState(() => _selected = best);
  }

  String _clock(int ts) {
    final d = DateTime.fromMillisecondsSinceEpoch(ts * 1000);
    String two(int n) => n.toString().padLeft(2, '0');
    final time = '${two(d.hour)}:${two(d.minute)}';
    return widget.to - widget.from > 86400
        ? '${two(d.day)}/${two(d.month)} $time'
        : time;
  }

  @override
  Widget build(BuildContext context) {
    const small = TextStyle(fontSize: 10, color: AppColors.comment);
    final all = [
      for (final s in widget.series) ...s.values.whereType<double>()
    ];
    if (all.isEmpty) {
      return Panel(
          child: Column(children: [
        Align(
            alignment: Alignment.centerLeft,
            child: Text(widget.title,
                style: const TextStyle(
                    fontSize: 11, fontWeight: FontWeight.bold))),
        const EmptyState('sin datos'),
      ]));
    }
    final selected = _selected != null && _selected! < widget.times.length
        ? _selected!
        : widget.times.length - 1;
    final top = max(1.0, widget.maxY ?? all.reduce(max) * 1.1);
    String show(double? v) => v == null ? '--' : widget.format(v);

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Text(widget.title,
                style:
                    const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
            const Spacer(),
            Text(_clock(widget.times[selected]), style: small),
          ]),
          const SizedBox(height: 4),
          Wrap(spacing: 16, children: [
            for (final s in widget.series)
              Row(mainAxisSize: MainAxisSize.min, children: [
                if (widget.series.length > 1) ...[
                  Container(width: 10, height: 3, color: s.color),
                  const SizedBox(width: 6),
                  Text('${s.name} ', style: small),
                ],
                Text(show(s.values[selected]),
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.bold)),
              ]),
          ]),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, box) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => _touch(d.localPosition.dx, box.maxWidth),
              onHorizontalDragUpdate: (d) =>
                  _touch(d.localPosition.dx, box.maxWidth),
              child: CustomPaint(
                size: Size(box.maxWidth, 90),
                painter: _LinePainter(
                    widget,
                    top,
                    _selected == null ? null : selected,
                    Theme.of(context).colorScheme.onSurface,
                    Theme.of(context).colorScheme.surface),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(_clock(widget.from), style: small),
            Text(_clock(widget.to), style: small),
          ]),
          const SizedBox(height: 6),
          for (final s in widget.series)
            if (s.values.whereType<double>().toList() case final values
                when values.isNotEmpty)
              Text(
                  '${widget.series.length > 1 ? '${s.name}: ' : ''}'
                  'mín ${show(values.reduce(min))} · '
                  'media ${show(values.reduce((a, b) => a + b) / values.length)} · '
                  'máx ${show(values.reduce(max))}',
                  style: small),
        ],
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  final LineChart chart;
  final double top;
  final int? selected;
  final Color ink;
  final Color surface;
  _LinePainter(this.chart, this.top, this.selected, this.ink, this.surface);

  @override
  void paint(Canvas canvas, Size size) {
    final span = chart.to - chart.from;
    // El servidor promedia en unos 120 tramos: más separación es un hueco.
    final gap = max(60, span / 120) * 2.5;
    double x(int i) => (chart.times[i] - chart.from) / span * size.width;
    double y(double v) => size.height * (1 - (v / top).clamp(0.0, 1.0));

    final grid = Paint()
      ..color = ink.withValues(alpha: 0.1)
      ..strokeWidth = 1;
    for (final part in [0.0, 0.5, 1.0]) {
      final line = size.height * part;
      canvas.drawLine(Offset(0, line), Offset(size.width, line), grid);
      if (part < 1) {
        final label = TextPainter(
            text: TextSpan(
                text: chart.format(top * (1 - part)),
                style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 9,
                    color: AppColors.comment)),
            textDirection: TextDirection.ltr)
          ..layout();
        label.paint(canvas, Offset(0, line + 1));
      }
    }
    if (selected != null) {
      canvas.drawLine(Offset(x(selected!), 0), Offset(x(selected!), size.height),
          Paint()..color = ink.withValues(alpha: 0.4));
    }
    for (final s in chart.series) {
      final path = Path();
      int? last;
      for (int i = 0; i < s.values.length; i++) {
        final v = s.values[i];
        if (v == null) continue;
        if (last == null || chart.times[i] - chart.times[last] > gap) {
          path.moveTo(x(i), y(v));
          path.lineTo(x(i) + 0.1, y(v)); // un punto suelto también se ve
        } else {
          path.lineTo(x(i), y(v));
        }
        last = i;
      }
      canvas.drawPath(
          path,
          Paint()
            ..color = s.color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round);
      final v = selected == null ? null : s.values[selected!];
      if (v != null) {
        final dot = Offset(x(selected!), y(v));
        canvas.drawCircle(dot, 6, Paint()..color = surface);
        canvas.drawCircle(dot, 4, Paint()..color = s.color);
      }
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) => true;
}
