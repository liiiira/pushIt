import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/domain/domain.dart';
import 'package:pushit/features/composer/presentation/widgets/composer_labels.dart';

void main() {
  test('megabytesOf counts 1,000,000 bytes, rounded down', () {
    expect(megabytesOf(999999), 0);
    expect(megabytesOf(1000000), 1);
    expect(megabytesOf(184999999), 184);
    expect(megabytesOf(maxVideoSizeBytes), 300);
  });
}
