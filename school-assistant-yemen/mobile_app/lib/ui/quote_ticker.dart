import 'package:flutter/material.dart';

const quotes = [
  'بالعلم نرتقي، وبالإتقان نبني.',
  'تعلّم اليوم، لتصنع الغد.',
  'العلم بداية كل نهضة.',
  'ازرع معرفةً، واترك أثرًا.',
  'ثمرة العلم حُسن العمل.',
  'الإدارة أمانة، والقيادة قدوة.',
  'خطّط بوعي، وأنجز بإتقان.',
  'وضوح الأهداف يُحسن توجيه الجهود.',
  'بالعدل تُبنى الثقة.',
  'حُسن التدبير مفتاح الإنجاز.',
  'عِلمٌ ينير، وإدارةٌ تُثمر.',
  'نعلّم بإخلاص، ونقود بحكمة.',
];

/// Continuously moving quote bar at the bottom of the dashboard. Tap to pause / resume.
class QuoteTicker extends StatefulWidget {
  const QuoteTicker({super.key});
  @override
  State<QuoteTicker> createState() => _QuoteTickerState();
}

class _QuoteTickerState extends State<QuoteTicker> with SingleTickerProviderStateMixin {
  static const _style = TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w600, height: 1.2);
  static const _speed = 38.0; // pixels per second
  late final AnimationController _c = AnimationController(vsync: this);
  double _width = 0;

  Widget _sequence() => Row(
        mainAxisSize: MainAxisSize.min,
        textDirection: TextDirection.rtl,
        children: [
          for (final q in quotes) ...[
            Text(q, style: _style, textDirection: TextDirection.rtl),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 18),
              child: Text('✦', style: TextStyle(color: Color(0xFFE2C25A), fontSize: 13)),
            ),
          ],
        ],
      );

  double _measure(double textScale) {
    var w = 0.0;
    for (final q in quotes) {
      final tp = TextPainter(
        text: TextSpan(text: q, style: _style),
        textDirection: TextDirection.rtl,
        textScaler: TextScaler.linear(textScale),
      )..layout();
      final sep = TextPainter(
        text: const TextSpan(text: '✦', style: TextStyle(fontSize: 13)),
        textDirection: TextDirection.rtl,
        textScaler: TextScaler.linear(textScale),
      )..layout();
      w += tp.width + sep.width + 36;
    }
    return w;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(14.5) / 14.5;
    final w = _measure(scale);
    if ((w - _width).abs() > 1) {
      _width = w;
      _c.duration = Duration(milliseconds: (w / _speed * 1000).round());
      _c.repeat();
    }
    return GestureDetector(
      onTap: () => _c.isAnimating ? _c.stop() : _c.repeat(),
      child: Container(
        height: 46,
        decoration: const BoxDecoration(
          gradient: LinearGradient(colors: [Color(0xFF0F2547), Color(0xFF123A5E), Color(0xFF0F8F7E)]),
          border: Border(top: BorderSide(color: Color(0xFFC9A227), width: 2)),
        ),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            height: double.infinity,
            alignment: Alignment.center,
            color: const Color(0xFFC9A227),
            child: const Icon(Icons.auto_stories_rounded, color: Color(0xFF0F2547), size: 22),
          ),
          Expanded(
            child: LayoutBuilder(builder: (context, box) {
              final copies = (box.maxWidth / (_width <= 0 ? 1 : _width)).ceil() + 2;
              return ClipRect(
                child: AnimatedBuilder(
                  animation: _c,
                  builder: (context, child) => Transform.translate(
                    // Arabic reading direction: text enters from the left and moves to the right
                    offset: Offset(_c.value * _width, 0),
                    child: child,
                  ),
                  child: OverflowBox(
                    maxWidth: double.infinity,
                    alignment: Alignment.centerRight,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      textDirection: TextDirection.rtl,
                      children: [for (var i = 0; i < copies; i++) _sequence()],
                    ),
                  ),
                ),
              );
            }),
          ),
        ]),
      ),
    );
  }
}
