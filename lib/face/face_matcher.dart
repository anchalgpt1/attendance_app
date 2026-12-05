import 'dart:math' as math;
import 'dart:typed_data';

import '../models.dart';
import 'tflite_face_matcher.dart';

sealed class FaceResult {
  const FaceResult();
}

class FaceFound extends FaceResult {
  const FaceFound(this.embedding);
  final List<double> embedding;
}

class NoFace extends FaceResult {
  const NoFace();
}

class MultipleFaces extends FaceResult {
  const MultipleFaces();
}

abstract class FaceMatcher {
  /// The on-device matcher; tests override with a fake.
  static FaceMatcher instance = TfliteFaceMatcher();

  String get modelId;
  Future<FaceResult> analyze(Uint8List preparedJpeg);
}

/// Initial threshold; tuned later.
const double matchThreshold = 0.60;

double cosineSimilarity(List<double> a, List<double> b) {
  if (a.isEmpty || b.isEmpty) {
    throw ArgumentError('Embeddings must not be empty');
  }
  if (a.length != b.length) {
    throw ArgumentError(
      'Embedding length mismatch: ${a.length} vs ${b.length}',
    );
  }
  var dot = 0.0, na = 0.0, nb = 0.0;
  for (var i = 0; i < a.length; i++) {
    dot += a[i] * b[i];
    na += a[i] * a[i];
    nb += b[i] * b[i];
  }
  if (na == 0 || nb == 0) return 0;
  return dot / (math.sqrt(na) * math.sqrt(nb));
}

sealed class MatchOutcome {
  const MatchOutcome();
}

class Matched extends MatchOutcome {
  const Matched(this.score);
  final double score;
}

class NotMatched extends MatchOutcome {
  const NotMatched(this.score);
  final double score;
}

class IncompatibleModel extends MatchOutcome {
  const IncompatibleModel();
}

MatchOutcome compareFaces({
  required Employee employee,
  required List<double> probe,
  required String modelId,
}) {
  final stored = employee.faceEmbedding;
  if (employee.embeddingModel != modelId ||
      stored.isEmpty ||
      stored.length != probe.length) {
    return const IncompatibleModel();
  }
  final score = cosineSimilarity(stored, probe);
  return score >= matchThreshold ? Matched(score) : NotMatched(score);
}

class FaceSearch {
  const FaceSearch(this.employee, this.score);

  /// Best-scoring worker, or null if none reached [matchThreshold].
  final Employee? employee;

  /// Best score seen; 0 if no worker was comparable.
  final double score;
}

/// 1:N search. Skips workers whose model or embedding length is incompatible.
FaceSearch searchFaces({
  required List<Employee> employees,
  required List<double> probe,
  required String modelId,
}) {
  Employee? best;
  double? bestScore;
  for (final employee in employees) {
    final outcome = compareFaces(
      employee: employee,
      probe: probe,
      modelId: modelId,
    );
    final score = switch (outcome) {
      Matched(:final score) => score,
      NotMatched(:final score) => score,
      IncompatibleModel() => null,
    };
    if (score == null) continue;
    if (bestScore == null || score > bestScore) {
      bestScore = score;
      best = employee;
    }
  }
  if (best == null || bestScore! < matchThreshold) {
    return FaceSearch(null, bestScore ?? 0);
  }
  return FaceSearch(best, bestScore);
}
