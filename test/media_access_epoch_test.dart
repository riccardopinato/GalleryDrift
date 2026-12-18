import 'package:flutter_test/flutter_test.dart';
import 'package:gallerydrift/services/media_access_epoch.dart';

void main() {
  test('out-of-order MediaStore replies are discarded after revalidation', () {
    final scope = MediaAccessEpoch();
    final pending = scope.begin();
    final resumed = scope.begin();
    expect(scope.isCurrent(pending), isFalse);
    expect(scope.isCurrent(resumed), isTrue);
  });

  test('only full to full may retain an open media snapshot', () {
    final scope = MediaAccessEpoch();
    expect(scope.canKeepOpenViews(fullAccess: false), isFalse); // denied
    expect(scope.canKeepOpenViews(fullAccess: true), isFalse); // first grant
    expect(scope.canKeepOpenViews(fullAccess: true), isTrue); // unchanged full
    expect(scope.canKeepOpenViews(fullAccess: false), isFalse); // revoked/partial
    expect(scope.canKeepOpenViews(fullAccess: false), isFalse); // partial A -> B
    expect(scope.canKeepOpenViews(fullAccess: true), isFalse); // reauthorized
  });
}
