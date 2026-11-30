import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_object_detection/google_mlkit_object_detection.dart';

/// On-device object detection using Google ML Kit.
/// Provides instant, offline object detection without network latency.
class LocalVisionService {
  ObjectDetector? _detector;
  bool _isInitialized = false;

  /// Initialize the ML Kit object detector with classification enabled.
  Future<void> initialize() async {
    if (_isInitialized) return;

    try {
      final options = ObjectDetectorOptions(
        mode: DetectionMode.single,
        classifyObjects: true,
        multipleObjects: true,
      );
      _detector = ObjectDetector(options: options);
      _isInitialized = true;
      debugPrint('[LocalVisionService] ML Kit object detector initialized.');
    } catch (e) {
      debugPrint('[LocalVisionService] Init error: $e');
    }
  }

  /// Detect objects in an image from raw bytes.
  /// Returns a list of detected objects with labels and bounding boxes.
  Future<List<LocalDetectedObject>> detectObjectsFromBytes(
    Uint8List imageBytes,
  ) async {
    if (!_isInitialized || _detector == null) {
      await initialize();
    }

    if (_detector == null) return [];

    try {
      // Use camera frame format - MLKit expects proper image dimensions
      final inputImage = InputImage.fromBytes(
        bytes: imageBytes,
        metadata: InputImageMetadata(
          size: const Size(640, 480),
          rotation: InputImageRotation.rotation0deg,
          format: InputImageFormat.nv21,
          bytesPerRow: 640,
        ),
      );

      final objects = await _detector!.processImage(inputImage);
      final results = <LocalDetectedObject>[];

      for (final obj in objects) {
        final label = obj.labels.isNotEmpty
            ? obj.labels.first.text
            : 'Unknown Object';
        final confidence = obj.labels.isNotEmpty
            ? obj.labels.first.confidence
            : 0.0;

        results.add(
          LocalDetectedObject(
            label: label,
            confidence: confidence,
            boundingBox: MLKitRect.fromMLKitRect(obj.boundingBox),
          ),
        );
      }

      debugPrint('[LocalVisionService] Detected ${results.length} objects.');
      return results;
    } catch (e) {
      debugPrint('[LocalVisionService] Detection error: $e');
      return [];
    }
  }

  /// Detect objects from an InputImage (for camera frames).
  Future<List<LocalDetectedObject>> detectObjects(InputImage inputImage) async {
    if (!_isInitialized || _detector == null) {
      await initialize();
    }

    if (_detector == null) return [];

    try {
      final objects = await _detector!.processImage(inputImage);
      final results = <LocalDetectedObject>[];

      for (final obj in objects) {
        final label = obj.labels.isNotEmpty
            ? obj.labels.first.text
            : 'Unknown Object';
        final confidence = obj.labels.isNotEmpty
            ? obj.labels.first.confidence
            : 0.0;

        results.add(
          LocalDetectedObject(
            label: label,
            confidence: confidence,
            boundingBox: MLKitRect.fromMLKitRect(obj.boundingBox),
          ),
        );
      }

      return results;
    } catch (e) {
      debugPrint('[LocalVisionService] Detection error: $e');
      return [];
    }
  }

  /// Check if the service is ready for detection.
  bool get isReady => _isInitialized && _detector != null;

  /// Dispose the detector to free resources.
  void dispose() {
    _detector?.close();
    _detector = null;
    _isInitialized = false;
    debugPrint('[LocalVisionService] Disposed.');
  }
}

/// Represents a locally detected object with bounding box information.
class LocalDetectedObject {
  final String label;
  final double confidence;
  final MLKitRect boundingBox;

  const LocalDetectedObject({
    required this.label,
    required this.confidence,
    required this.boundingBox,
  });

  /// Convert to a simple map for serialization.
  Map<String, dynamic> toMap() => {
    'label': label,
    'confidence': confidence,
    'left': boundingBox.left,
    'top': boundingBox.top,
    'right': boundingBox.right,
    'bottom': boundingBox.bottom,
  };

  @override
  String toString() =>
      'LocalDetectedObject(label: $label, confidence: ${(confidence * 100).toStringAsFixed(1)}%)';
}

/// Wrapper around MLKit's Rect to avoid conflicts with dart:ui Rect.
class MLKitRect {
  final double left;
  final double top;
  final double right;
  final double bottom;

  const MLKitRect(this.left, this.top, this.right, this.bottom);

  /// Create from MLKit's dart:ui Rect.
  factory MLKitRect.fromMLKitRect(Rect rect) {
    return MLKitRect(rect.left, rect.top, rect.right, rect.bottom);
  }

  double get width => right - left;
  double get height => bottom - top;

  @override
  String toString() =>
      'MLKitRect(left: $left, top: $top, right: $right, bottom: $bottom)';
}
