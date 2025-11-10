import 'dart:ui';

class OcrResult {
  const OcrResult({required this.text, required this.bounds});

  final String text;
  final Rect bounds;
}
