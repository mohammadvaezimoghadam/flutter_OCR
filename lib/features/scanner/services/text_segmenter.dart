import 'dart:collection';
import 'dart:io';
import 'dart:math';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_tesseract_ocr/flutter_tesseract_ocr.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

import '../models/segmentation_result.dart';
import '../models/text_segment.dart';

class TextSegmenter {
  TextSegmenter._();

  static final TextSegmenter instance = TextSegmenter._();

  Future<SegmentationResult> segmentImage(String imagePath) async {
    final bytes = await File(imagePath).readAsBytes();
    final decoded = img.decodeImage(bytes);
    if (decoded == null) {
      return SegmentationResult(
        scannedPreview: Uint8List(0),
        segments: const [],
        extractedText: '',
      );
    }

    final grayscale = decoded.clone();
    img.grayscale(grayscale);

    final enhanced = _enhance(grayscale);
    final scannedPreview = _wrapWithBorder(enhanced);

    final binary = enhanced.clone();
    const threshold = 0.6; // tuned for dark text on light background

    for (int y = 0; y < binary.height; y++) {
      for (int x = 0; x < binary.width; x++) {
        final pixel = enhanced.getPixel(x, y);
        final luma = pixel.luminance / 255.0;
        final value = luma < threshold ? 255 : 0;
        binary.setPixelRgba(x, y, value, value, value, 255);
      }
    }

    _dilateBinary(binary, kernelWidth: 9, kernelHeight: 3);

    final visited = List.generate(
      binary.height,
      (_) => List<bool>.filled(binary.width, false),
    );

    final segmentRects = <Rect>[];
    const minArea = 2500; // adjust for removing small noise
    const minWidth = 25;
    const minHeight = 20;
    const minDarkRatio = 0.35; // require at least 35% dark pixels

    for (int y = 0; y < binary.height; y++) {
      for (int x = 0; x < binary.width; x++) {
        if (visited[y][x]) continue;
        if (binary.getPixel(x, y).r == 0) {
          visited[y][x] = true;
          continue;
        }

        final queue = Queue<Point<int>>();
        queue.add(Point(x, y));
        visited[y][x] = true;

        int minX = x, maxX = x, minY = y, maxY = y;

        while (queue.isNotEmpty) {
          final point = queue.removeFirst();
          minX = min(minX, point.x);
          maxX = max(maxX, point.x);
          minY = min(minY, point.y);
          maxY = max(maxY, point.y);

          for (final neighbor in _neighbors(
            point,
            binary.width,
            binary.height,
          )) {
            if (visited[neighbor.y][neighbor.x]) continue;
            if (binary.getPixel(neighbor.x, neighbor.y).r == 0) {
              visited[neighbor.y][neighbor.x] = true;
              continue;
            }
            visited[neighbor.y][neighbor.x] = true;
            queue.add(neighbor);
          }
        }

        final boxWidth = maxX - minX + 1;
        final boxHeight = maxY - minY + 1;
        final area = boxWidth * boxHeight;

        if (area < minArea || boxWidth < minWidth || boxHeight < minHeight) {
          continue;
        }

        final darkRatio = _computeDarkRatio(
          binary,
          minX: minX,
          minY: minY,
          maxX: maxX,
          maxY: maxY,
        );
        if (darkRatio < minDarkRatio) {
          continue;
        }

        final expanded = _expandBounds(
          minX,
          minY,
          maxX,
          maxY,
          enhanced.width,
          enhanced.height,
          padding: 4,
        );

        segmentRects.add(
          Rect.fromLTWH(
            expanded.left.toDouble(),
            expanded.top.toDouble(),
            expanded.width.toDouble(),
            expanded.height.toDouble(),
          ),
        );
      }
    }

    final mergedSegments = _mergeAndCropSegments(enhanced, segmentRects);
    mergedSegments.sort((a, b) => a.bounds.top.compareTo(b.bounds.top));

    final segmentTexts = await _runTesseractOnSegments(
      image: enhanced,
      segments: mergedSegments,
    );

    final segments = <TextSegment>[];
    final buffer = StringBuffer();
    for (int i = 0; i < mergedSegments.length; i++) {
      final text = segmentTexts[i].trim();
      segments.add(mergedSegments[i].copyWith(text: text));
      if (text.isNotEmpty) buffer.writeln(text);
    }

    return SegmentationResult(
      scannedPreview: scannedPreview,
      segments: segments,
      extractedText: buffer.toString().trim(),
    );
  }

  img.Image _enhance(img.Image grayscale) {
    final working = grayscale.clone();
    for (int y = 0; y < working.height; y++) {
      for (int x = 0; x < working.width; x++) {
        final pixel = working.getPixel(x, y);
        double luma = pixel.luminance / 255.0;
        luma = ((luma - 0.3) * 1.8 + 0.55).clamp(0.0, 1.0);
        luma = luma < 0.4
            ? pow(luma, 0.8).toDouble()
            : pow(luma, 1.2).toDouble();
        int value;
        if (luma >= 0.8) {
          value = 255;
        } else if (luma <= 0.18) {
          value = 0;
        } else {
          value = (luma * 255).round();
        }
        working.setPixelRgba(x, y, value, value, value, 255);
      }
    }

    return working;
  }

  Uint8List _wrapWithBorder(img.Image image) {
    const border = 12;
    final bordered = img.Image(
      width: image.width + border * 2,
      height: image.height + border * 2,
    );
    for (int y = 0; y < bordered.height; y++) {
      for (int x = 0; x < bordered.width; x++) {
        bordered.setPixelRgba(x, y, 245, 245, 245, 255);
      }
    }
    for (int y = 0; y < image.height; y++) {
      for (int x = 0; x < image.width; x++) {
        final pixel = image.getPixel(x, y);
        bordered.setPixelRgba(
          x + border,
          y + border,
          pixel.r,
          pixel.g,
          pixel.b,
          pixel.a,
        );
      }
    }
    return Uint8List.fromList(img.encodeJpg(bordered, quality: 90));
  }

  Future<List<String>> _runTesseractOnSegments({
    required img.Image image,
    required List<TextSegment> segments,
  }) async {
    try {
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/scan_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await file.writeAsBytes(img.encodePng(image));

      final results = <String>[];
      for (final segment in segments) {
        final left = segment.bounds.left.round();
        final top = segment.bounds.top.round();
        final width = segment.bounds.width.round();
        final height = segment.bounds.height.round();
        final text = await FlutterTesseractOcr.extractText(
          file.path,
          language: 'fas',
          args: {
            "preserve_interword_spaces": "1",
            "rectangle": [left, top, width, height],
          },
        );
        results.add(text);
      }

      await file.delete();
      return results;
    } catch (e) {
      debugPrint('Tesseract failed: $e');
      return List.filled(segments.length, '');
    }
  }

  double _computeDarkRatio(
    img.Image binary, {
    required int minX,
    required int minY,
    required int maxX,
    required int maxY,
  }) {
    int darkCount = 0;
    for (int yy = minY; yy <= maxY; yy++) {
      for (int xx = minX; xx <= maxX; xx++) {
        if (binary.getPixel(xx, yy).r == 255) {
          darkCount++;
        }
      }
    }
    final area = (maxX - minX + 1) * (maxY - minY + 1);
    return area == 0 ? 0 : darkCount / area;
  }

  Iterable<Point<int>> _neighbors(Point<int> p, int width, int height) sync* {
    for (int dy = -1; dy <= 1; dy++) {
      for (int dx = -1; dx <= 1; dx++) {
        if (dx == 0 && dy == 0) continue;
        final nx = p.x + dx;
        final ny = p.y + dy;
        if (nx < 0 || ny < 0 || nx >= width || ny >= height) continue;
        yield Point(nx, ny);
      }
    }
  }

  _ExpandedBounds _expandBounds(
    int minX,
    int minY,
    int maxX,
    int maxY,
    int width,
    int height, {
    int padding = 0,
  }) {
    final left = max(0, minX - padding);
    final top = max(0, minY - padding);
    final right = min(width - 1, maxX + padding);
    final bottom = min(height - 1, maxY + padding);
    return _ExpandedBounds(left, top, right - left + 1, bottom - top + 1);
  }
}

List<TextSegment> _mergeAndCropSegments(img.Image source, List<Rect> rects) {
  if (rects.isEmpty) return const <TextSegment>[];

  final sorted = [...rects]
    ..sort((a, b) {
      final dy = a.top.compareTo(b.top);
      return dy.abs() < 4 ? a.left.compareTo(b.left) : dy;
    });

  final List<Rect> mergedRects = [];
  Rect current = sorted.first;
  const verticalOverlapFactor = 0.4;
  final gapThreshold = source.width * 0.03;

  for (int i = 1; i < sorted.length; i++) {
    final next = sorted[i];
    if (_shouldMerge(current, next, verticalOverlapFactor, gapThreshold)) {
      final left = min(current.left, next.left);
      final top = min(current.top, next.top);
      final right = max(current.right, next.right);
      final bottom = max(current.bottom, next.bottom);
      current = Rect.fromLTRB(left, top, right, bottom);
    } else {
      mergedRects.add(current);
      current = next;
    }
  }
  mergedRects.add(current);

  return mergedRects.map((rect) {
    final left = rect.left.floor().clamp(0, source.width - 1);
    final top = rect.top.floor().clamp(0, source.height - 1);
    final width = rect.width.ceil().clamp(1, source.width - left);
    final height = rect.height.ceil().clamp(1, source.height - top);
    final cropped = img.copyCrop(
      source,
      x: left,
      y: top,
      width: width,
      height: height,
    );
    return TextSegment(
      imageBytes: Uint8List.fromList(img.encodeJpg(cropped, quality: 90)),
      bounds: Rect.fromLTWH(
        left.toDouble(),
        top.toDouble(),
        width.toDouble(),
        height.toDouble(),
      ),
    );
  }).toList();
}

bool _shouldMerge(
  Rect a,
  Rect b,
  double verticalOverlapFactor,
  double gapThreshold,
) {
  final overlapTop = max(a.top, b.top);
  final overlapBottom = min(a.bottom, b.bottom);
  final overlapHeight = overlapBottom - overlapTop;
  final minHeight = min(a.height, b.height);
  final verticalOverlap =
      overlapHeight > 0 && overlapHeight >= minHeight * verticalOverlapFactor;

  final gap = b.left - a.right;
  final horizontalClose = gap >= 0 && gap <= gapThreshold;

  final horizontalOverlap = b.left <= a.right && b.right >= a.left;

  return (verticalOverlap && horizontalClose) || horizontalOverlap;
}

void _dilateBinary(
  img.Image image, {
  required int kernelWidth,
  required int kernelHeight,
}) {
  final halfW = kernelWidth ~/ 2;
  final halfH = kernelHeight ~/ 2;
  final result = img.Image(width: image.width, height: image.height);

  for (int y = 0; y < image.height; y++) {
    for (int x = 0; x < image.width; x++) {
      bool shouldSet = false;
      for (int ky = -halfH; ky <= halfH && !shouldSet; ky++) {
        final ny = y + ky;
        if (ny < 0 || ny >= image.height) continue;
        for (int kx = -halfW; kx <= halfW; kx++) {
          final nx = x + kx;
          if (nx < 0 || nx >= image.width) continue;
          if (image.getPixel(nx, ny).r == 255) {
            shouldSet = true;
            break;
          }
        }
      }
      final value = shouldSet ? 255 : 0;
      result.setPixelRgba(x, y, value, value, value, 255);
    }
  }

  for (int y = 0; y < image.height; y++) {
    for (int x = 0; x < image.width; x++) {
      final pixel = result.getPixel(x, y);
      image.setPixelRgba(x, y, pixel.r, pixel.g, pixel.b, pixel.a);
    }
  }
}

class _ExpandedBounds {
  _ExpandedBounds(this.left, this.top, this.width, this.height);

  final int left;
  final int top;
  final int width;
  final int height;
}
