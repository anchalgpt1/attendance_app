import 'package:flutter_test/flutter_test.dart';

import 'package:attendance_app/face/face_matcher.dart';
import 'package:attendance_app/models.dart';

Employee emp(List<double> e, {String model = 'm1'}) =>
    Employee(id: 'e1', name: 'A', faceEmbedding: e, embeddingModel: model);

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

  group('searchFaces', () {
    Employee e(String id, List<double> v, {String model = 'm1'}) =>
        Employee(id: id, name: id, faceEmbedding: v, embeddingModel: model);
    final three = [
      e('1', [1, 0]),
      e('2', [0, 1]),
      e('3', [0.9, 0.1]),
    ];

    test('returns best match', () {
      final r = searchFaces(employees: three, probe: [1, 0], modelId: 'm1');
      expect(r.employee?.id, '1');
      expect(r.score, closeTo(1.0, 1e-9));
    });

    test('null when below threshold', () {
      final r = searchFaces(employees: three, probe: [-1, 0], modelId: 'm1');
      expect(r.employee, isNull);
    });

    test('skips other model', () {
      final r = searchFaces(
        employees: [
          e('old', [1, 0], model: 'old'),
        ],
        probe: [1, 0],
        modelId: 'm1',
      );
      expect(r.employee, isNull);
      expect(r.score, 0);
    });

    test('empty list', () {
      final r = searchFaces(employees: [], probe: [1, 0], modelId: 'm1');
      expect(r.employee, isNull);
      expect(r.score, 0);
    });
  });
}
