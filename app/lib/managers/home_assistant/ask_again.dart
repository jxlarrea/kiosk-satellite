/// The wait before Home Assistant is asked again for something it refused
/// for now, as for an entity that is not loaded yet after a restart (issue
/// #2271): 2 seconds, twice as long each time up to a minute. [asked] is
/// how many times it was asked again before.
Duration askAgainWait(int asked) =>
    Duration(seconds: asked < 5 ? 2 << asked : 60);
