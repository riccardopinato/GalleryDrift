/// Prevents a slow MediaStore refresh from reviving a stale permission scope.
final class MediaAccessEpoch {
  int _revision = 0;
  bool _wasFull = false;

  int begin() => ++_revision;
  bool isCurrent(int revision) => revision == _revision;

  /// Old open views may only survive a recheck from full access to full access.
  /// Partial access can change without reporting a different permission enum.
  bool canKeepOpenViews({required bool fullAccess}) {
    final keep = _wasFull && fullAccess;
    _wasFull = fullAccess;
    return keep;
  }
}
