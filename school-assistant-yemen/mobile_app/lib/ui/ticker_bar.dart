import 'dart:async';

import 'package:flutter/material.dart';

const tickerPhrases = [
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

/// Continuously scrolling strip of motivational phrases. Tap to pause / resume.
class TickerBar extends StatefulWidget {
  const TickerBar({super.key});
  @override
  State<TickerBar> createState() => _TickerBarState();
}

class _TickerBarState extends State<TickerBar> {
  final _ctl = ScrollController();
  Timer? _timer;
  bool _paused = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 30), (_) {
      if (_paused || !_ctl.hasClients) return;
      _ctl.jumpTo(_ctl.offset + 1.2);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => setState(() => _paused = !_paused),
      child: Container(
        height: 44,
        decoration: const BoxDecoration(
          gradient: LinearGradient(colors: [Color(0xFF0F2547), Color(0xFF0F5F6E), Color(0xFF0F8F7E)]),
          border: Border(top: BorderSide(color: Color(0xFFC9A227), width: 2)),
        ),
        child: SafeArea(
          top: false,
          child: ListView.builder(
            controller: _ctl,
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            itemBuilder: (_, i) => Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.auto_awesome, size: 14, color: Color(0xFFC9A227)),
                  const SizedBox(width: 10),
                  Text(tickerPhrases[i % tickerPhrases.length],
                      style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
