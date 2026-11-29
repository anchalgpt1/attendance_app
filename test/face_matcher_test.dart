import 'package:flutter_test/flutter_test.dart';

import 'package:attendance_app/face/face_matcher.dart';
import 'package:attendance_app/models.dart';

Employee emp(List<double> e, {String model = 'm1'}) => Employee(
  id: 'e1',
  siteId: 's1',
  name: 'A',
  faceEmbedding: e,
  embeddingModel: model,
);

void main() {
  test('cosineSimilarity basics', () {
    expect(cosineSimilarity([1, 0], [1, 0]), closeTo(1, 1e-9));
    expect(cosineSimilarity([1, 0], [0, 1]), closeTo(0, 1e-9));
    expect(cosineSimilarity([1, 0], [-1, 0]), closeTo(-1, 1e-9));
  });

  test('cosineSimilarity rejects bad input', () {
    expect(() => cosineSimilarity([1, 0], [1]), throwsArgumentError);
    expect(() => cosineSimilarity([], []), throwsArgumentError);
  });

  test('compareFaces: Matched at exactly the threshold', () {
    // cosine([3,4],[1,0]) = 3/5 = 0.6 exactly
    final r = compareFaces(employee: emp([3, 4]), probe: [1, 0], modelId: 'm1');
    expect(matchThreshold, 0.60);
    expect(r, isA<Matched>());
    expect((r as Matched).score, 0.6);
  });

  test('compareFaces: NotMatched just below the threshold', () {
    final r = compareFaces(
      employee: emp([2.99, 4]),
      probe: [1, 0],
      modelId: 'm1',
    );
    expect(r, isA<NotMatched>());
  });

  test('compareFaces incompatible', () {
    expect(
      compareFaces(
        employee: emp([1, 0], model: 'm2'),
        probe: [1, 0],
        modelId: 'm1',
      ),
      isA<IncompatibleModel>(),
    );
    expect(
      compareFaces(employee: emp([1, 0]), probe: [1, 0, 0], modelId: 'm1'),
      isA<IncompatibleModel>(),
    );
  });
}
