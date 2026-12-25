/// 32-bit FNV-1a over UTF-16 code units.
///
/// Unlike [String.hashCode] the result is identical in every process, so it is
/// safe to persist. Pass a previous result as [seed] to continue hashing after
/// a prefix without concatenating strings.
int fnv1a32(String input, {int seed = 0x811c9dc5}) {
  int hash = seed;
  for (int i = 0; i < input.length; i++) {
    hash = ((hash ^ input.codeUnitAt(i)) * 0x01000193) & 0xffffffff;
  }
  return hash;
}
