import 'package:flutter_test/flutter_test.dart';
import 'package:pushit/app/data_source.dart';

void main() {
  test('reads the data source by name, fake by default', () {
    expect(DataSource.fromName('remote'), DataSource.remote);
    expect(DataSource.fromName('fake'), DataSource.fake);
    expect(DataSource.fromName(''), DataSource.fake);
    expect(DataSource.fromName('staging'), DataSource.fake);
  });
}
