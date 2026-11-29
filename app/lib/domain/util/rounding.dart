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

/// Sum [values] the way Python's built-in `sum()` does.
///
/// CPython (3.12 and later) sums floats with the **Neumaier compensated**
/// algorithm.  A naive accumulation can differ from it in the last bits — and
/// a difference in the last bit is enough to flip a `round(..., 1)` when the
/// value sits exactly on a `.x5` boundary (the mean of the dish scores of a
/// restaurant does that regularly).  The implementation below is the very
/// algorithm of CPython, so both sides produce bit-identical sums.
///
/// The order of the values does not matter: the compensated sum of the few
/// terms of this project is the same for every order.
double sumLikePython(Iterable<double> values) {
  var result = 0.0;
  var compensation = 0.0;
  for (final value in values) {
    final t = result + value;
    if (result.abs() >= value.abs()) {
      compensation += (result - t) + value;
    } else {
      compensation += (value - t) + result;
    }
    result = t;
  }
  return result + compensation;
}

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
  final rawExponent = ((bits >> 52) & BigInt.from(0x7FF)).toInt();
  var mantissa = bits & BigInt.from(0xFFFFFFFFFFFFF);
  int exponent;
  if (rawExponent == 0) {
    exponent = -1074;
  } else {
    mantissa = mantissa | (BigInt.one << 52);
    exponent = rawExponent - 1075;
  }
  if (exponent >= 0) {
    return (numerator: mantissa << exponent, denominator: BigInt.one);
  }
  return (numerator: mantissa, denominator: BigInt.one << -exponent);
}

/// The raw IEEE-754 bits of a double.
///
/// `ByteData.getUint64` is **not** supported by dart2js (the web build) and a
/// 64 bit `int` is not reliable there either, so the bits are read through an
/// `Int32List` view of a `Float64List` and assembled with `BigInt` — which
/// works identically on the VM, on the web and on the device.
BigInt _doubleBits(double value) {
  final doubles = Float64List(1);
  doubles[0] = value;
  final words = Int32List.view(doubles.buffer);
  final first = BigInt.from(words[0].toUnsigned(32));
  final second = BigInt.from(words[1].toUnsigned(32));
  if (_isLittleEndian) {
    return (second << 32) | first;
  }
  return (first << 32) | second;
}

/// Whether the platform stores the least significant byte first.
final bool _isLittleEndian = () {
  final bytes = ByteData(2)..setUint16(0, 1, Endian.little);
  return bytes.getUint8(0) == 1;
}();

/// 10 to the power of [exponent].
BigInt _pow10(int exponent) {
  var result = BigInt.one;
  for (var i = 0; i < exponent; i++) {
    result *= BigInt.from(10);
  }
  return result;
}
