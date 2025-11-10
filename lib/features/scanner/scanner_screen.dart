import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'models/segmentation_result.dart';
import 'models/text_segment.dart';
import 'segment_preview_screen.dart';
import 'services/text_segmenter.dart';

class ScannerScreen extends StatefulWidget {
  const ScannerScreen({super.key});

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen> {
  final ImagePicker _picker = ImagePicker();
  File? _capturedImage;
  bool _isProcessing = false;
  List<TextSegment> _segments = const [];
  Uint8List? _scannedPreview;
  String? _error;
  String _extractedText = '';

  Future<void> _captureAndSegment() async {
    setState(() {
      _error = null;
    });

    final XFile? image = await _picker.pickImage(
      source: ImageSource.camera,
      imageQuality: 100,
    );

    if (image == null) {
      return;
    }

    final String sourcePath = await _prepareImageForCrop(image.path);

    final CroppedFile? cropped = await ImageCropper().cropImage(
      sourcePath: sourcePath,
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: 'برش تصویر',
          toolbarColor: Colors.black87,
          toolbarWidgetColor: Colors.white,
          activeControlsWidgetColor: Colors.teal,
          lockAspectRatio: false,
          aspectRatioPresets: const [
            CropAspectRatioPreset.original,
            CropAspectRatioPreset.ratio4x3,
            CropAspectRatioPreset.ratio3x2,
            CropAspectRatioPreset.square,
          ],
        ),
        IOSUiSettings(
          title: 'برش تصویر',
          aspectRatioPresets: const [
            CropAspectRatioPreset.original,
            CropAspectRatioPreset.ratio4x3,
            CropAspectRatioPreset.ratio3x2,
            CropAspectRatioPreset.square,
          ],
        ),
      ],
    );

    if (cropped == null) {
      return;
    }

    setState(() {
      _capturedImage = File(cropped.path);
      _isProcessing = true;
      _segments = const [];
      _scannedPreview = null;
      _extractedText = '';
    });

    try {
      final rootToken = RootIsolateToken.instance!;
      final Map<String, dynamic> rawResult = await compute(_segmentImageTask, {
        'path': cropped.path,
        'token': rootToken,
      });
      final Uint8List? preview = rawResult['preview'] as Uint8List?;
      final List<TextSegment> segments =
          (rawResult['segments'] as List<dynamic>).map((dynamic item) {
            final map = item as Map<String, dynamic>;
            return TextSegment(
              imageBytes: map['bytes'] as Uint8List,
              bounds: Rect.fromLTWH(
                (map['left'] as num).toDouble(),
                (map['top'] as num).toDouble(),
                (map['width'] as num).toDouble(),
                (map['height'] as num).toDouble(),
              ),
              text: (map['text'] as String?) ?? '',
            );
          }).toList();
      final String extractedText = (rawResult['text'] as String).trim();

      if (!mounted) return;
      setState(() {
        _segments = segments;
        _scannedPreview = (preview == null || preview.isEmpty) ? null : preview;
        _extractedText = extractedText;
      });
      if ((_segments.isNotEmpty || _scannedPreview != null) && mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => SegmentPreviewScreen(
              segments: _segments,
              scannedPreview: _scannedPreview,
              extractedText: _extractedText,
            ),
          ),
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _isProcessing = false;
        });
      }
    }
  }

  Future<String> _prepareImageForCrop(String path) async {
    try {
      final bytes = await File(path).readAsBytes();
      final decoded = img.decodeImage(bytes);
      if (decoded == null) return path;

      final upscaled = img.copyResize(
        decoded,
        width: (decoded.width * 1.3).round(),
        height: (decoded.height * 1.3).round(),
        interpolation: img.Interpolation.cubic,
      );

      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/pre_crop_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      await file.writeAsBytes(img.encodeJpg(upscaled, quality: 95));
      return file.path;
    } catch (e) {
      debugPrint('Pre-crop upscale failed: $e');
      return path;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('اسکن کارت ملی'), centerTitle: true),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_capturedImage != null)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.file(_capturedImage!, fit: BoxFit.cover),
                        )
                      else
                        Container(
                          height: 220,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: Theme.of(context).hintColor,
                            ),
                          ),
                          child: const Center(
                            child: Text('هنوز عکسی ثبت نشده است'),
                          ),
                        ),
                      const SizedBox(height: 24),
                      if (_isProcessing)
                        const Center(child: CircularProgressIndicator()),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: Text(
                            _error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      if (!_isProcessing && _error == null)
                        _buildSummarySection(context),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _isProcessing ? null : _captureAndSegment,
                icon: const Icon(Icons.camera_alt_outlined),
                label: const Text('گرفتن عکس و جداسازی نواحی'),
              ),
              if (_segments.isNotEmpty || _scannedPreview != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => SegmentPreviewScreen(
                            segments: _segments,
                            scannedPreview: _scannedPreview,
                            extractedText: _extractedText,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.grid_view_rounded),
                    label: const Text('مشاهده نواحی تشخیص شده'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSummarySection(BuildContext context) {
    if (_segments.isEmpty && _scannedPreview == null) {
      return const Text(
        'بعد از جداسازی نواحی، نتیجه اینجا نشان داده می‌شود.',
        textAlign: TextAlign.center,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_scannedPreview != null)
          Card(
            margin: const EdgeInsets.only(bottom: 16),
            elevation: 1,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Image.memory(_scannedPreview!, fit: BoxFit.contain),
            ),
          ),
        if (_extractedText.isNotEmpty)
          Card(
            margin: const EdgeInsets.only(bottom: 16),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                _extractedText,
                textAlign: TextAlign.right,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ),
        Text(
          'تعداد نواحی تشخیص داده شده: ${_segments.length}',
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
      ],
    );
  }
}

Future<Map<String, dynamic>> _segmentImageTask(
  Map<String, dynamic> args,
) async {
  final rootToken = args['token'] as RootIsolateToken;
  final String path = args['path'] as String;
  BackgroundIsolateBinaryMessenger.ensureInitialized(rootToken);

  final SegmentationResult result = await TextSegmenter.instance.segmentImage(
    path,
  );
  return <String, dynamic>{
    'preview': result.scannedPreview.isEmpty ? null : result.scannedPreview,
    'segments': result.segments
        .map(
          (TextSegment segment) => <String, dynamic>{
            'bytes': segment.imageBytes,
            'left': segment.bounds.left,
            'top': segment.bounds.top,
            'width': segment.bounds.width,
            'height': segment.bounds.height,
            'text': segment.text,
          },
        )
        .toList(),
    'text': result.extractedText,
  };
}
