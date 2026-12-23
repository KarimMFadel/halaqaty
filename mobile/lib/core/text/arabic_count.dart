/// The Arabic noun form after [count], which its last two digits decide:
/// [few] for 3 to 10, [many] for 11 to 99, and [other] after round hundreds.
/// Zero, one and two have their own words, so callers name them first.
String arabicCounted(
  int count, {
  required String few,
  required String many,
  required String other,
}) =>
    switch (count % 100) {
      >= 3 && <= 10 => few,
      >= 11 => many,
      _ => other,
    };
