/// Typed failures for the Character-Aware Speaker & Gender Attribution pipeline.
/// Allows UI and callers to handle rate limits, malformed JSON, missing API keys,
/// and invalid segments without brittle string matching.
sealed class DubbingFailure implements Exception {
  final String message;
  final Object? cause;

  const DubbingFailure(this.message, {this.cause});

  @override
  String toString() => '$runtimeType: $message';
}

/// Thrown when an API key is missing from environment variables or settings storage.
final class MissingApiKeyFailure extends DubbingFailure {
  final String providerName;

  const MissingApiKeyFailure(this.providerName)
      : super('Missing API key for $providerName. Configure it in Settings or environment.');
}

/// Thrown when Groq or Gemini returns HTTP 429 or quota exhaustion.
final class RateLimitFailure extends DubbingFailure {
  final String providerName;
  final Duration? retryAfter;

  RateLimitFailure(
    this.providerName, {
    this.retryAfter,
    super.cause,
  }) : super(
          retryAfter != null
              ? '$providerName rate limit exceeded. Retry after ${retryAfter.inSeconds}s.'
              : '$providerName rate limit exceeded.',
        );
}

/// Thrown when Gemini/Groq returns non-JSON or violates the expected schema.
final class MalformedJsonFailure extends DubbingFailure {
  final String rawPayload;

  const MalformedJsonFailure(
    super.message, {
    required this.rawPayload,
    super.cause,
  });
}

/// Thrown when transcription or attribution produces empty or invalidly overlapping segments.
final class InvalidSegmentsFailure extends DubbingFailure {
  const InvalidSegmentsFailure(super.message, {super.cause});
}

/// Thrown when `ffmpeg` / `ffmpeg.exe` is missing or fails during local media processing.
final class FfmpegNotFoundFailure extends DubbingFailure {
  const FfmpegNotFoundFailure([
    super.message =
        'FFmpeg executable not found in PATH or project tools/ folder. Please place ffmpeg.exe in tools/ or add it to PATH.',
  ]);
}

/// Thrown when an HTTP/network/IO error occurs while communicating with an API or local worker.
final class DubbingNetworkFailure extends DubbingFailure {
  final int? statusCode;

  const DubbingNetworkFailure(
    super.message, {
    this.statusCode,
    super.cause,
  });
}
