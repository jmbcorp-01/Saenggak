import 'package:material_ui/material_ui.dart';

import '../theme/tokens.dart';

/// The address behind the QR code: the site's /get, which sends an iPhone to
/// the App Store and an Android phone to Google Play.
const appGetUrl = 'https://saenggak.app/get';

/// The QR code for [appGetUrl], made once with error correction M, one
/// string per row, `1` for a dark module. A fixed address needs no QR
/// library: regenerate these rows only if the address changes.
const _modules = [
  '1111111001111000101111111',
  '1000001000111001001000001',
  '1011101010110010101011101',
  '1011101010001110001011101',
  '1011101010001010001011101',
  '1000001011000001101000001',
  '1111111010101010101111111',
  '0000000010000000000000000',
  '1011111001011110001111100',
  '0011010010001010100100010',
  '0100111001000001101111011',
  '0010010111110001011000001',
  '1100111110110101011110111',
  '1101000010001100100101010',
  '1011101111000111111111011',
  '1001000001001010111110001',
  '1000011110001111111110100',
  '0000000011000001100011000',
  '1111111001111110101010111',
  '1000001010010010100011001',
  '1011101011111111111110100',
  '1011101011001000111011111',
  '1011101010001010000001101',
  '1000001001000011110111001',
  '1111111011100110000111111',
];

/// [appGetUrl] as a QR code, dark on light in both themes so every phone
/// camera reads it.
class AppQr extends StatelessWidget {
  const AppQr({super.key, this.size = 104});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: appGetUrl,
      child: Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(size * 0.12),
        decoration: BoxDecoration(color: const Color(0xFFFFFFFF), borderRadius: BorderRadius.circular(SgRadius.md)),
        child: const CustomPaint(painter: _QrPainter()),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  const _QrPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final n = _modules.length;
    final cell = size.shortestSide / n;
    final path = Path();
    for (var y = 0; y < n; y++) {
      final row = _modules[y];
      for (var x = 0; x < n; x++) {
        if (row.codeUnitAt(x) == 0x31) path.addRect(Rect.fromLTWH(x * cell, y * cell, cell + 0.02, cell + 0.02));
      }
    }
    canvas.drawPath(path, Paint()..color = const Color(0xFF151515));
  }

  @override
  bool shouldRepaint(_QrPainter oldDelegate) => false;
}
