// Strumenti per riprodurre in Dart il comportamento del motore Python
// (backend/generator): stesso generatore casuale di `random.Random(seed)`,
// stesso arrotondamento di `round()`, ordinamenti stabili come `sorted()`.
// Con questi il piano generato nell'app è identico a quello della webapp a
// parità di profilo e seed (test/motore_golden_test.dart).

typedef Json = Map<String, dynamic>;

/// Mersenne Twister MT19937 con il seeding di CPython (`random.Random(int)`).
class PyRandom {
  PyRandom(int seed) {
    _seed(seed.abs());
  }

  static const _n = 624, _m = 397;
  final List<int> _mt = List<int>.filled(_n, 0);
  int _mti = _n + 1;

  void _initGenrand(int s) {
    _mt[0] = s & 0xffffffff;
    for (_mti = 1; _mti < _n; _mti++) {
      final prev = _mt[_mti - 1] ^ (_mt[_mti - 1] >> 30);
      _mt[_mti] = (_mul32(1812433253, prev) + _mti) & 0xffffffff;
    }
  }

  /// Prodotto modulo 2^32 senza perdere bit (Dart sul web ha 53 bit).
  static int _mul32(int a, int b) {
    final aHi = (a >> 16) & 0xffff, aLo = a & 0xffff;
    return ((((aHi * b) & 0xffff) << 16) + aLo * b) & 0xffffffff;
  }

  void _seed(int n) {
    final key = <int>[];
    var x = BigInt.from(n);
    final mask = BigInt.from(0xffffffff);
    if (x == BigInt.zero) key.add(0);
    while (x > BigInt.zero) {
      key.add((x & mask).toInt());
      x = x >> 32;
    }
    _initGenrand(19650218);
    var i = 1, j = 0;
    for (var k = _n > key.length ? _n : key.length; k > 0; k--) {
      final prev = _mt[i - 1] ^ (_mt[i - 1] >> 30);
      _mt[i] = ((_mt[i] ^ _mul32(prev, 1664525)) + key[j] + j) & 0xffffffff;
      i++;
      j++;
      if (i >= _n) {
        _mt[0] = _mt[_n - 1];
        i = 1;
      }
      if (j >= key.length) j = 0;
    }
    for (var k = _n - 1; k > 0; k--) {
      final prev = _mt[i - 1] ^ (_mt[i - 1] >> 30);
      _mt[i] = ((_mt[i] ^ _mul32(prev, 1566083941)) - i) & 0xffffffff;
      i++;
      if (i >= _n) {
        _mt[0] = _mt[_n - 1];
        i = 1;
      }
    }
    _mt[0] = 0x80000000;
    _mti = _n;
  }

  int _genrand() {
    if (_mti >= _n) {
      int y;
      var kk = 0;
      for (; kk < _n - _m; kk++) {
        y = (_mt[kk] & 0x80000000) | (_mt[kk + 1] & 0x7fffffff);
        _mt[kk] = _mt[kk + _m] ^ (y >> 1) ^ ((y & 1) != 0 ? 0x9908b0df : 0);
      }
      for (; kk < _n - 1; kk++) {
        y = (_mt[kk] & 0x80000000) | (_mt[kk + 1] & 0x7fffffff);
        _mt[kk] = _mt[kk + (_m - _n)] ^ (y >> 1) ^ ((y & 1) != 0 ? 0x9908b0df : 0);
      }
      y = (_mt[_n - 1] & 0x80000000) | (_mt[0] & 0x7fffffff);
      _mt[_n - 1] = _mt[_m - 1] ^ (y >> 1) ^ ((y & 1) != 0 ? 0x9908b0df : 0);
      _mti = 0;
    }
    var y = _mt[_mti++];
    y ^= y >> 11;
    y ^= (y << 7) & 0x9d2c5680;
    y ^= (y << 15) & 0xefc60000;
    y ^= y >> 18;
    return y & 0xffffffff;
  }

  /// `random.random()`: float in [0, 1) con 53 bit.
  double random() {
    final a = _genrand() >> 5, b = _genrand() >> 6;
    return (a * 67108864.0 + b) * (1.0 / 9007199254740992.0);
  }

  int _getrandbits(int k) => _genrand() >> (32 - k);

  int _randbelow(int n) {
    final k = n.bitLength;
    var r = _getrandbits(k);
    while (r >= n) {
      r = _getrandbits(k);
    }
    return r;
  }

  /// `random.randint(a, b)`.
  int randint(int a, int b) => a + _randbelow(b - a + 1);

  /// `random.shuffle(x)`.
  void shuffle<T>(List<T> x) {
    for (var i = x.length - 1; i > 0; i--) {
      final j = _randbelow(i + 1);
      final t = x[i];
      x[i] = x[j];
      x[j] = t;
    }
  }

  /// `random.choices(population, weights=pesi, k=1)[0]`.
  T scegliPesato<T>(List<T> popolazione, List<double> pesi) {
    final cum = <double>[];
    var acc = 0.0;
    for (final w in pesi) {
      acc += w;
      cum.add(acc);
    }
    final totale = cum.last;
    if (totale <= 0) throw StateError('pesi tutti nulli');
    final x = random() * totale;
    // bisect_right tra 0 e n-1
    var lo = 0, hi = popolazione.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (x < cum[mid]) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return popolazione[lo];
  }
}

/// `round(x, n)` di Python: arrotondamento corretto con la mezza al pari.
double pyRound(num x, int n) {
  final v = x.toDouble();
  if (v.isNaN || v.isInfinite) return v;
  final q = _arrotondaScalato(v, n);
  return double.parse('${q}e-$n');
}

/// `round(x)` di Python: intero, mezza al pari.
int pyRoundInt(num x) {
  if (x is int) return x;
  return _arrotondaScalato(x.toDouble(), 0).toInt();
}

/// x * 10^n arrotondato all'intero (mezza al pari), calcolato in modo esatto.
BigInt _arrotondaScalato(double v, int n) {
  if (v == 0) return BigInt.zero;
  final neg = v < 0;
  final (mant, esp) = _scomponi(v.abs());
  var num = mant * BigInt.from(10).pow(n);
  var den = BigInt.one;
  if (esp >= 0) {
    num = num << esp;
  } else {
    den = den << -esp;
  }
  var q = num ~/ den;
  final r2 = (num - q * den) * BigInt.two;
  if (r2 > den || (r2 == den && q.isOdd)) q += BigInt.one;
  return neg ? -q : q;
}

/// (mantissa intera, esponente) con v = mantissa * 2^esponente.
(BigInt, int) _scomponi(double v) {
  var esp = 0;
  var m = v;
  // porta la mantissa a intero esatto (al più 1074 passi per i subnormali)
  while (m != m.truncateToDouble()) {
    m *= 2;
    esp--;
  }
  while (m >= 9007199254740992.0) {
    m /= 2;
    esp++;
  }
  return (BigInt.from(m), esp);
}

/// Confronto tra tuple come in Python (numeri e stringhe, poi lunghezza).
int confrontaTuple(List a, List b) {
  final n = a.length < b.length ? a.length : b.length;
  for (var i = 0; i < n; i++) {
    final c = confronta(a[i], b[i]);
    if (c != 0) return c;
  }
  return a.length.compareTo(b.length);
}

int confronta(dynamic a, dynamic b) {
  if (a is num && b is num) return a.compareTo(b);
  if (a is bool && b is bool) return (a ? 1 : 0).compareTo(b ? 1 : 0);
  if (a is String && b is String) return a.compareTo(b);
  if (a is List && b is List) return confrontaTuple(a, b);
  throw ArgumentError('confronto non supportato: $a, $b');
}

/// `list.sort(key=...)` / `sorted(...)`: stabile, con reverse che non
/// inverte l'ordine degli elementi uguali (come Python).
void ordinaStabile<T>(List<T> l, dynamic Function(T) chiave, {bool reverse = false}) {
  ordinaCon(l, (a, b) => confronta(chiave(a), chiave(b)), reverse: reverse);
}

void ordinaCon<T>(List<T> l, int Function(T, T) cmp, {bool reverse = false}) {
  final idx = List<int>.generate(l.length, (i) => i);
  final copia = List<T>.of(l);
  idx.sort((i, j) {
    final c = reverse ? -cmp(copia[i], copia[j]) : cmp(copia[i], copia[j]);
    return c != 0 ? c : i.compareTo(j);
  });
  for (var i = 0; i < l.length; i++) {
    l[i] = copia[idx[i]];
  }
}

List<T> ordinata<T>(Iterable<T> it, dynamic Function(T) chiave, {bool reverse = false}) {
  final l = List<T>.of(it);
  ordinaCon(l, (a, b) => confronta(chiave(a), chiave(b)), reverse: reverse);
  return l;
}

/// `min(l, key=...)`: il primo elemento minimo.
T minPer<T>(Iterable<T> l, dynamic Function(T) chiave) {
  T? best;
  dynamic kb;
  var primo = true;
  for (final x in l) {
    final k = chiave(x);
    if (primo || confronta(k, kb) < 0) {
      best = x;
      kb = k;
      primo = false;
    }
  }
  if (primo) throw StateError('min di una sequenza vuota');
  return best as T;
}

/// `max(l, key=...)`: il primo elemento massimo.
T maxPer<T>(Iterable<T> l, dynamic Function(T) chiave) {
  T? best;
  dynamic kb;
  var primo = true;
  for (final x in l) {
    final k = chiave(x);
    if (primo || confronta(k, kb) > 0) {
      best = x;
      kb = k;
      primo = false;
    }
  }
  if (primo) throw StateError('max di una sequenza vuota');
  return best as T;
}

/// Verità alla Python: null, 0, "", liste e mappe vuote sono falsi.
bool vero(dynamic v) {
  if (v == null || v == false) return false;
  if (v is num) return v != 0;
  if (v is String) return v.isNotEmpty;
  if (v is Iterable) return v.isNotEmpty;
  if (v is Map) return v.isNotEmpty;
  return true;
}

/// Copia profonda di un JSON (mappe e liste).
dynamic copiaProfonda(dynamic v) {
  if (v is Map) return <String, dynamic>{for (final e in v.entries) e.key as String: copiaProfonda(e.value)};
  if (v is List) return [for (final x in v) copiaProfonda(x)];
  return v;
}

/// `math.ceil` e `math.floor` su numeri.
int ceil(num x) => x is int ? x : x.ceil();
int floor(num x) => x is int ? x : x.floor();

/// `x // y` per interi (verso meno infinito, come Python).
int divInt(int a, int b) => (a / b).floor();

/// `{x:g}` di Python per i numeri del riepilogo (4.0 -> "4", 3.5 -> "3.5").
String formatG(num x) {
  if (x == x.roundToDouble()) return x.toInt().toString();
  return x.toString();
}
