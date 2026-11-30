import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../../core/storage/preferences_service.dart';
import '../../../../core/theme/theme_provider.dart';

class TableStatusCard extends StatefulWidget {
  const TableStatusCard({
    super.key,
    required this.name,
    required this.isOccupied,
    required this.consumption,
    required this.startTime,
    required this.primaryColor,
    this.style = CardStyle.gradient,
    required this.hasTimer,
    required this.onTap,
  });

  final String name;
  final bool isOccupied;
  final double consumption;
  final DateTime? startTime;
  final Color primaryColor;
  final CardStyle style;
  final bool hasTimer;
  final VoidCallback onTap;

  @override
  State<TableStatusCard> createState() => _TableStatusCardState();
}

class _TableStatusCardState extends State<TableStatusCard> with SingleTickerProviderStateMixin {
  Ticker? _ticker;
  Duration _elapsed = Duration.zero;
  DateTime? _startTime;
  final _prefs = PreferencesService();

  @override
  void initState() {
    super.initState();
    _startTime = widget.startTime;
    _ticker = createTicker(_tick);
    _refreshTimer();
  }

  @override
  void didUpdateWidget(TableStatusCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.hasTimer) {
      _ticker?.stop();
      _elapsed = Duration.zero;
      return;
    }
    if (oldWidget.startTime != widget.startTime || oldWidget.isOccupied != widget.isOccupied) {
      _startTime = widget.startTime;
      if (widget.isOccupied && _startTime != null) {
        _elapsed = DateTime.now().difference(_startTime!);
      } else {
        _elapsed = Duration.zero;
      }
    }
    _refreshTimer();
  }

  @override
  void dispose() {
    _ticker?.dispose();
    super.dispose();
  }

  void _tick(Duration _) {
    final start = _startTime;
    if (!mounted || start == null) return;
    final next = DateTime.now().difference(start);
    if (next.inSeconds != _elapsed.inSeconds) {
      setState(() => _elapsed = next);
    }
  }

  void _refreshTimer() {
    final ticker = _ticker;
    if (ticker == null) return;
    if (widget.hasTimer && widget.isOccupied && _startTime != null) {
      _elapsed = DateTime.now().difference(_startTime!);
      if (!ticker.isActive) ticker.start();
    } else {
      ticker.stop();
    }
  }

  double get _timeCost {
    final rate = _prefs.hourlyRate;
    if (rate <= 0) return 0;
    return ((_elapsed.inSeconds / 3600) * rate).ceilToDouble();
  }

  String get _elapsedStr {
    final hours = _elapsed.inHours;
    final minutes = _elapsed.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = _elapsed.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.primaryColor;
    final timeCost = widget.hasTimer ? _timeCost : 0.0;
    final totalCost = widget.consumption + timeCost;
    final solidWhite = widget.style == CardStyle.solidWhite;
    final outlined = widget.style == CardStyle.outlined;
    final contentColor = solidWhite ? Colors.white.withValues(alpha: 0.92) : color;

    return GestureDetector(
      onTap: widget.onTap,
      child: Container(
        decoration:
            solidWhite
                ? BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  color: color,
                  border: Border.all(color: Colors.white.withValues(alpha: 0.28), width: 1.5),
                )
                : outlined
                ? BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  color: const Color(0xFF1A1A1A),
                  border: Border.all(color: color, width: 2),
                )
                : BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [color.withValues(alpha: 0.22), const Color(0xFF1A1A1A)],
                  ),
                  border: Border.all(color: color.withValues(alpha: 0.5), width: 2),
                ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: 160,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  widget.hasTimer ? Icons.table_bar_rounded : Icons.restaurant_menu,
                  size: 34,
                  color: contentColor,
                ),
                const SizedBox(height: 4),
                Text(
                  widget.name,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: contentColor, fontWeight: FontWeight.bold, fontSize: 14),
                ),
                const SizedBox(height: 2),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color:
                        solidWhite
                            ? Colors.white.withValues(alpha: 0.22)
                            : color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    widget.isOccupied ? 'OCUPADA' : 'LIBRE',
                    style: TextStyle(
                      color: contentColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ),
                if (widget.isOccupied && widget.hasTimer) ...[
                  const SizedBox(height: 3),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.timer, size: 13, color: Colors.white38),
                      const SizedBox(width: 4),
                      Text(
                        _elapsedStr,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  if (timeCost > 0) ...[
                    const SizedBox(height: 1),
                    Text(
                      'Tiempo: \$${timeCost.toStringAsFixed(2)}',
                      style: const TextStyle(color: Colors.orangeAccent, fontSize: 11),
                    ),
                  ],
                ],
                if (widget.isOccupied && widget.consumption > 0) ...[
                  const SizedBox(height: 1),
                  Text(
                    'Consumo: \$${widget.consumption.toStringAsFixed(2)}',
                    style: const TextStyle(color: Colors.white54, fontSize: 11),
                  ),
                ],
                if (widget.isOccupied) ...[
                  const SizedBox(height: 1),
                  Text(
                    'Total: \$${totalCost.toStringAsFixed(2)}',
                    style: const TextStyle(
                      color: Colors.greenAccent,
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
