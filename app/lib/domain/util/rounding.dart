/// Rounding helpers that reproduce Python's `round()` semantics exactly.
///
/// The Dart side of NutriAccess AI must produce **the same numbers** as the
/// Python engine (`src/nutriaccess/`), so the rounding used there has to be
/// reproduced bit-for-bit:
///
/// * Python's `round(x, n)` rounds the **exact binary value** of the double to
///   `n` decimal places using "round half to even".
/// * Dart's `double.round()` rounds half **away from zero** and `toStringAsFixed`
///   does the same — neither matches Python.
///
/// The implementation below decomposes the double into its exact rational value
/// (`mantissa × 2^exponent`), scales it by `10^digits` with `BigInt` and
/// applies round-half-to-even.  The result is converted back with a single
/// IEEE division, which is correctly rounded — the same double Python returns.
library;

import 'dart:typed_data';

/// Round [value] to [digits] decimal places using Python's `round()` rules.
///
/// Python applies *round half to even* to the exact binary value of the
/// double, so `round(0.125, 2) == 0.12` and `round(0.135, 2) == 0.14`.
double roundLikePython(double value, int digits) {
  if (!value.isFinite) return value;
  if (digits < 0) {
    final factor = _pow10(-digits).toDouble();
    return roundLikePython(value * factor, 0) / factor;
  }
  final negative = value < 0;
  final magnitude = negative ? -value : value;

  final exact = _exactFraction(magnitude);
  final numerator = exact.numerator * _pow10(digits);
  final denominator = exact.denominator;

  var quotient = numerator ~/ denominator;
  final remainder = numerator - quotient * denominator;
  final twice = remainder * BigInt.two;
  if (twice > denominator || (twice == denominator && quotient.isOdd)) {
    quotient += BigInt.one;
  }
  final result = quotient.toDouble() / _pow10(digits).toDouble();
  return negative ? -result : result;
}

/// The exact rational value of a non-negative finite double.
({BigInt numerator, BigInt denominator}) _exactFraction(double value) {
  final bits = _doubleBits(value);
  final rawExponent = ((bits >> 52) & 0x7FF).toInt();
  var mantissa = bits & 0xFFFFFFFFFFFFF;
  int exponent;
  if (rawExponent == 0) {
    exponent = -1074;
  } else {
    mantissa |= 1 << 52;
    exponent = rawExponent - 1075;
  }
  if (exponent >= 0) {
    return (numerator: BigInt.from(mantissa) << exponent, denominator: BigInt.one);
  }
  return (numerator: BigInt.from(mantissa), denominator: BigInt.one << -exponent);
}

/// The raw IEEE-754 bits of a double.
int _doubleBits(double value) {
  final bytes = ByteData(8)..setFloat64(0, value);
  return bytes.getUint64(0);
}

/// 10 to the power of [exponent].
BigInt _pow10(int exponent) {
  var result = BigInt.one;
  for (var i = 0; i < exponent; i++) {
    result *= BigInt.from(10);
  }
  return result;
}
