import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

class VisualSignsGallery extends StatelessWidget {
  const VisualSignsGallery({super.key});

  @override
  Widget build(BuildContext context) {
    final textColor = AppTheme.textPrimary(context);
    final muted = AppTheme.textSecondary(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'ADR Turuncu Levhalar (Kemler / UN)',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: textColor,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Üst bölüm Tehlike No (Kemler), alt bölüm 4 haneli UN No. "X" = Su kullanma!',
          style: TextStyle(fontSize: 12.5, color: muted),
        ),
        const SizedBox(height: 10),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: 1.08,
          children: const [
            _OrangePlateCard(
              kemler: '33',
              un: '1203',
              name: 'Benzin',
              detail: 'Çok kolay alevlenir sıvı (Sınıf 3)',
            ),
            _OrangePlateCard(
              kemler: '30',
              un: '1202',
              name: 'Motorin / Dizel',
              detail: 'Alevlenir sıvı (Sınıf 3)',
            ),
            _OrangePlateCard(
              kemler: '23',
              un: '1965',
              name: 'LPG Gazı',
              detail: 'Alevlenir gaz · Havadan ağır!',
            ),
            _OrangePlateCard(
              kemler: 'X423',
              un: '1428',
              name: 'Sodyum Metali',
              detail: 'SU KULLANMA! Suyla alevlenir gaz',
            ),
            _OrangePlateCard(
              kemler: '268',
              un: '1017',
              name: 'Klor Gazı',
              detail: 'Zehirli + Aşındırıcı gaz (Maske şart)',
            ),
            _OrangePlateCard(
              kemler: '80',
              un: '1830',
              name: 'Sülfürik Asit',
              detail: 'Aşındırıcı madde (Sınıf 8)',
            ),
          ],
        ),
        const SizedBox(height: 20),
        Text(
          'ADR 9 Tehlike Sınıfı Etiketleri',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: textColor,
          ),
        ),
        const SizedBox(height: 10),
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
          childAspectRatio: 0.88,
          children: const [
            _AdrDiamondCard(
              cls: '1',
              label: 'Patlayıcı',
              bg: Color(0xFFF97316),
              fg: Colors.black,
              icon: Icons.flare_rounded,
            ),
            _AdrDiamondCard(
              cls: '2.1',
              label: 'Alevlenir Gaz',
              bg: Color(0xFFDC2626),
              fg: Colors.white,
              icon: Icons.local_fire_department_rounded,
            ),
            _AdrDiamondCard(
              cls: '3',
              label: 'Alevlenir Sıvı',
              bg: Color(0xFFEF4444),
              fg: Colors.white,
              icon: Icons.whatshot_rounded,
            ),
            _AdrDiamondCard(
              cls: '4.3',
              label: 'Suyla Tepkime',
              bg: Color(0xFF2563EB),
              fg: Colors.white,
              icon: Icons.water_drop_rounded,
            ),
            _AdrDiamondCard(
              cls: '5.1',
              label: 'Yükseltgen',
              bg: Color(0xFFFACC15),
              fg: Colors.black,
              icon: Icons.blur_circular_rounded,
            ),
            _AdrDiamondCard(
              cls: '6.1',
              label: 'Zehirli',
              bg: Colors.white,
              fg: Colors.black,
              icon: Icons.dangerous_rounded,
            ),
            _AdrDiamondCard(
              cls: '7',
              label: 'Radyoaktif',
              bg: Color(0xFFFDE047),
              fg: Colors.black,
              icon: Icons.coronavirus_rounded,
            ),
            _AdrDiamondCard(
              cls: '8',
              label: 'Aşındırıcı',
              bg: Color(0xFF1E293B),
              fg: Colors.white,
              icon: Icons.science_rounded,
            ),
            _AdrDiamondCard(
              cls: '9',
              label: 'Muhtelif',
              bg: Color(0xFFE2E8F0),
              fg: Colors.black,
              icon: Icons.battery_alert_rounded,
            ),
          ],
        ),
        const SizedBox(height: 20),
        Text(
          'Kritik Trafik İşaret Levhaları',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: textColor,
          ),
        ),
        const SizedBox(height: 10),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: 1.35,
          children: const [
            _TrafficSignCard(
              shape: _SignShape.octagon,
              symbol: 'DUR',
              title: 'DUR (Tanzim)',
              meaning: 'Yol boş olsa da tam dur, kontrol et geç',
            ),
            _TrafficSignCard(
              shape: _SignShape.invertedTriangle,
              symbol: 'YOL VER',
              title: 'Yol Ver (Tanzim)',
              meaning: 'Tali yoldasın, ana yoldakilere yol ver',
            ),
            _TrafficSignCard(
              shape: _SignShape.diamondYellow,
              symbol: '',
              title: 'Ana Yol',
              meaning: 'Kavşaklarda ilk geçiş hakkı sende',
            ),
            _TrafficSignCard(
              shape: _SignShape.circleRedBar,
              symbol: '',
              title: 'Girişi Olmayan Yol',
              meaning: 'Tek yönlü sokağa ters giriş yasak',
            ),
            _TrafficSignCard(
              shape: _SignShape.circleBlueCross,
              symbol: 'X',
              title: 'Duraklama & Park Yasak',
              meaning: 'Çarpı (X): Kısa duraklama bile yasak!',
            ),
            _TrafficSignCard(
              shape: _SignShape.circleRedText,
              symbol: '4.0m',
              title: 'Gabari (Yükseklik)',
              meaning: 'Üst-alt ok: 4,00 m üzeri araç giremez',
            ),
          ],
        ),
      ],
    );
  }
}

class _OrangePlateCard extends StatelessWidget {
  const _OrangePlateCard({
    required this.kemler,
    required this.un,
    required this.name,
    required this.detail,
  });

  final String kemler;
  final String un;
  final String name;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          children: [
            Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: const Color(0xFFFF6B00),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: Colors.black, width: 2.5),
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      kemler,
                      style: const TextStyle(
                        color: Colors.black,
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                        letterSpacing: 1.5,
                      ),
                    ),
                  ),
                  Container(height: 2, color: Colors.black),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      un,
                      style: const TextStyle(
                        color: Colors.black,
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                        letterSpacing: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 12.5,
                color: AppTheme.textPrimary(context),
              ),
            ),
            Text(
              detail,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 10.5,
                color: AppTheme.textSecondary(context),
                height: 1.25,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AdrDiamondCard extends StatelessWidget {
  const _AdrDiamondCard({
    required this.cls,
    required this.label,
    required this.bg,
    required this.fg,
    required this.icon,
  });

  final String cls;
  final String label;
  final Color bg;
  final Color fg;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Transform.rotate(
              angle: math.pi / 4,
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: bg,
                  border: Border.all(color: Colors.black, width: 1.8),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Transform.rotate(
                  angle: -math.pi / 4,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(icon, size: 15, color: fg),
                      const SizedBox(height: 2),
                      Text(
                        cls,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          color: fg,
                          height: 1.0,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: AppTheme.textPrimary(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _SignShape {
  octagon,
  invertedTriangle,
  diamondYellow,
  circleRedBar,
  circleBlueCross,
  circleRedText,
}

class _TrafficSignCard extends StatelessWidget {
  const _TrafficSignCard({
    required this.shape,
    required this.symbol,
    required this.title,
    required this.meaning,
  });

  final _SignShape shape;
  final String symbol;
  final String title;
  final String meaning;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 48,
              height: 48,
              child: _buildIcon(),
            ),
            const SizedBox(height: 6),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 12.5,
                color: AppTheme.textPrimary(context),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              meaning,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 10.5,
                color: AppTheme.textSecondary(context),
                height: 1.25,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildIcon() {
    switch (shape) {
      case _SignShape.octagon:
        return Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xFFDC2626),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white, width: 2),
          ),
          child: const Text(
            'DUR',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              fontSize: 14,
            ),
          ),
        );
      case _SignShape.invertedTriangle:
        return CustomPaint(
          painter: _InvertedTrianglePainter(),
          child: const Center(
            child: Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: Text(
                'YOL\nVER',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 8.5,
                  fontWeight: FontWeight.w900,
                  color: Colors.black,
                  height: 1.0,
                ),
              ),
            ),
          ),
        );
      case _SignShape.diamondYellow:
        return Center(
          child: Transform.rotate(
            angle: math.pi / 4,
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: const Color(0xFFFACC15),
                border: Border.all(color: Colors.black, width: 2),
              ),
            ),
          ),
        );
      case _SignShape.circleRedBar:
        return Container(
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: Color(0xFFDC2626),
            shape: BoxShape.circle,
          ),
          child: Container(
            width: 30,
            height: 8,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        );
      case _SignShape.circleBlueCross:
        return Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xFF1D4ED8),
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFFDC2626), width: 4.5),
          ),
          child: const Icon(
            Icons.close_rounded,
            color: Color(0xFFDC2626),
            size: 32,
          ),
        );
      case _SignShape.circleRedText:
        return Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFFDC2626), width: 4.5),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.arrow_drop_down_rounded,
                  size: 13, color: Colors.black),
              Text(
                symbol,
                style: const TextStyle(
                  color: Colors.black,
                  fontWeight: FontWeight.w900,
                  fontSize: 10.5,
                  height: 0.9,
                ),
              ),
              const Icon(Icons.arrow_drop_up_rounded,
                  size: 13, color: Colors.black),
            ],
          ),
        );
    }
  }
}

class _InvertedTrianglePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(4, 6)
      ..lineTo(size.width - 4, 6)
      ..lineTo(size.width / 2, size.height - 4)
      ..close();

    final fill = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    final stroke = Paint()
      ..color = const Color(0xFFDC2626)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(path, fill);
    canvas.drawPath(path, stroke);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
