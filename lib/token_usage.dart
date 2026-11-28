import 'dart:math' as math;

/// Token consumption reported by an OpenAI-compatible chat endpoint.
///
/// [input] is the full prompt size and includes [cached] prompt tokens.
class TokenUsage {
  const TokenUsage({
    this.input = 0,
    this.cached = 0,
    this.output = 0,
    this.requests = 0,
  });

  final int input;
  final int cached;
  final int output;
  final int requests;

  int get uncached => math.max(0, input - cached);
  int get total => input + output;
  bool get isEmpty => total == 0 && requests == 0;

  /// Share of input tokens served from the provider's prompt cache.
  double get cacheRate => input <= 0 ? 0 : cached / input;

  TokenUsage operator +(TokenUsage other) => TokenUsage(
    input: input + other.input,
    cached: cached + other.cached,
    output: output + other.output,
    requests: requests + other.requests,
  );

  /// Reads the `usage` object of a chat completion response or stream chunk.
  ///
  /// Supports OpenAI (`prompt_tokens_details.cached_tokens`), DeepSeek
  /// (`prompt_cache_hit_tokens` / `prompt_cache_miss_tokens`) and a few
  /// other common spellings used by compatible providers.
  static TokenUsage? fromApi(Object? raw) {
    if (raw is! Map) return null;
    int read(Object? value) =>
        value is num && value.isFinite && value > 0 ? value.round() : 0;
    final details = raw['prompt_tokens_details'] ?? raw['input_tokens_details'];
    final hit = raw['prompt_cache_hit_tokens'];
    final miss = raw['prompt_cache_miss_tokens'];
    var input = read(raw['prompt_tokens'] ?? raw['input_tokens']);
    if (input == 0 && (hit is num || miss is num)) input = read(hit) + read(miss);
    final cached = details is Map && details['cached_tokens'] is num
        ? read(details['cached_tokens'])
        : hit is num
        ? read(hit)
        : read(raw['cached_tokens'] ?? raw['cache_read_input_tokens']);
    final output = read(raw['completion_tokens'] ?? raw['output_tokens']);
    if (input == 0 && output == 0) return null;
    return TokenUsage(
      input: input,
      cached: math.min(cached, input),
      output: output,
      requests: 1,
    );
  }
}

/// Usage of one model on one local day.
class UsageRecord {
  const UsageRecord(this.day, this.model, this.usage);
  final String day;
  final String model;
  final TokenUsage usage;
}

/// Compact token count, e.g. `950`, `12.3K`, `1.25M`.
String compactTokens(int value) {
  String trim(String text) => text.contains('.')
      ? text.replaceFirst(RegExp(r'\.?0+$'), '')
      : text;
  if (value < 1000) return '$value';
  if (value < 1000000) {
    return '${trim((value / 1000).toStringAsFixed(value < 10000 ? 2 : 1))}K';
  }
  if (value < 1000000000) {
    return '${trim((value / 1000000).toStringAsFixed(value < 10000000 ? 2 : 1))}M';
  }
  return '${trim((value / 1000000000).toStringAsFixed(2))}B';
}

/// Full token count with thousands separators, e.g. `1,234,567`.
String groupedTokens(int value) {
  final digits = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}
