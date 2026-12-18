import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import '../models/translation_model.dart';
import 'ffmpeg_service.dart';

class ExportResult {
  final bool isSuccess;
  final String filePath;
  final String? displayLocation;
  final String fileType;
  final String? message;

  const ExportResult({
    required this.isSuccess,
    required this.filePath,
    this.displayLocation,
    required this.fileType,
    this.message,
  });
}

class ExportService {
  static const _mediaStoreChannel = MethodChannel('ai_video_translator/media_store');
  final FfmpegService _ffmpeg = FfmpegService();

  Future<Directory> _resolveWorkDir() async {
    final ext = await getExternalStorageDirectory() ?? await getApplicationDocumentsDirectory();
    final dir = Directory('${ext.path}/exports');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<ExportResult> exportSrtSubtitles({
    required String sourceVideoName,
    required String targetLanguage,
    required List<TimedSegment> segments,
  }) async {
    final workDir = await _resolveWorkDir();
    final sanitizedName = sourceVideoName.replaceAll(RegExp(r'\.[^.]+$'), '');
    final fileName = '${sanitizedName}_$targetLanguage.srt';
    final localPath = '${workDir.path}/$fileName';

    final buffer = StringBuffer();
    for (int i = 0; i < segments.length; i++) {
      buffer.writeln(segments[i].toSrtBlock(i + 1));
    }
    await File(localPath).writeAsString(buffer.toString(), flush: true);

    String publicPath = localPath;
    try {
      final saved = await _mediaStoreChannel.invokeMethod<String>('saveFileToDownloads', {
        'sourcePath': localPath,
        'displayName': fileName,
        'mimeType': 'application/x-subrip',
      });
      if (saved != null && saved.isNotEmpty) {
        publicPath = saved;
      }
    } catch (_) {}

    return ExportResult(
      isSuccess: true,
      filePath: localPath,
      displayLocation: publicPath,
      fileType: 'Subtitle (.srt)',
      message: 'Saved SRT to $publicPath',
    );
  }

  Future<ExportResult> exportTranslatedVideo({
    required String sourceVideoPath,
    required String sourceVideoName,
    required String targetLanguage,
    required VideoProbeInfo probeInfo,
    required List<TimedSegment> segments,
    String? dubbedAudioPath,
    required String antiCopyrightStyle,
    required String vocalRemovalMode,
    required double bgmVolume,
    required bool muxSubtitles,
    bool fast720pRender = true,
    bool enableBlurMask = false,
    double blurMaskY = 0.78,
    double blurMaskHeight = 0.14,
    String? logoPath,
    String logoPosition = 'top_right',
    double logoScale = 0.16,
    double logoX = 0.78,
    double logoY = 0.04,
    void Function(double progress, String status)? onProgress,
  }) async {
    final workDir = await _resolveWorkDir();
    final sanitizedName = sourceVideoName.replaceAll(RegExp(r'\.[^.]+$'), '');
    final ts = DateTime.now().millisecondsSinceEpoch;
    final fileName = '${sanitizedName}_${targetLanguage}_dubbed_$ts.mp4';
    final localPath = '${workDir.path}/$fileName';

    String? srtPath;
    if (muxSubtitles && segments.isNotEmpty) {
      final srtRes = await exportSrtSubtitles(
        sourceVideoName: sourceVideoName,
        targetLanguage: targetLanguage,
        segments: segments,
      );
      srtPath = srtRes.filePath;
    }

    await _ffmpeg.renderExportVideo(
      sourceVideoPath: sourceVideoPath,
      outputPath: localPath,
      probeInfo: probeInfo,
      dubbedAudioPath: dubbedAudioPath,
      srtPath: srtPath,
      antiCopyrightStyle: antiCopyrightStyle,
      vocalRemovalMode: vocalRemovalMode,
      bgmVolume: bgmVolume,
      muxSubtitles: muxSubtitles,
      fast720pRender: fast720pRender,
      enableBlurMask: enableBlurMask,
      blurMaskY: blurMaskY,
      blurMaskHeight: blurMaskHeight,
      logoPath: logoPath,
      logoPosition: logoPosition,
      logoScale: logoScale,
      logoX: logoX,
      logoY: logoY,
      onProgress: onProgress,
    );

    String publicPath = localPath;
    try {
      final saved = await _mediaStoreChannel.invokeMethod<String>('saveVideoToGallery', {
        'sourcePath': localPath,
        'displayName': fileName,
      });
      if (saved != null && saved.isNotEmpty) {
        publicPath = saved;
      }
    } catch (_) {}

    return ExportResult(
      isSuccess: true,
      filePath: localPath,
      displayLocation: publicPath,
      fileType: 'Video (.mp4)',
      message: 'Exported to Gallery/Device: $publicPath',
    );
  }
}
