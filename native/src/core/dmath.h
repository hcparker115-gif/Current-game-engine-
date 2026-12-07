// Deterministic maths: the same bits on every platform and compiler.
//
// The C library's sin, cos, atan, exp and log may differ in the last bit between
// platforms (glibc, MSVC, Apple libm, Emscripten), which is enough to make a long
// simulation drift apart. These are computed with fdlibm's algorithms in plain
// IEEE double arithmetic instead, so they give the same result everywhere. They
// are also the algorithms V8 uses for Math.sin/cos/atan/atan2/exp/log, so code
// ported from JavaScript reproduces it exactly (tests/test_dmath.cpp checks this
// against Node bit for bit).
//
// Build with -ffp-contract=off (GCC/clang) or /fp:precise (MSVC); see
// docs/determinism.md. sqrt needs no replacement: IEEE 754 requires it exact.
//
// The algorithms and constants are from fdlibm 5.3:
//
//   Copyright (C) 1993 by Sun Microsystems, Inc. All rights reserved.
//   Developed at SunSoft, a Sun Microsystems, Inc. business.
//   Permission to use, copy, modify, and distribute this software is freely
//   granted, provided that this notice is preserved.
#pragma once

#include <cmath>
#include <cstdint>
#include <cstring>

namespace current::dmath {

namespace detail {

inline int32_t hi(double x) { uint64_t b; std::memcpy(&b, &x, 8); return int32_t(b >> 32); }
inline uint32_t lo(double x) { uint64_t b; std::memcpy(&b, &x, 8); return uint32_t(b); }
inline double make(uint32_t h, uint32_t l) { const uint64_t b = (uint64_t(h) << 32) | l; double x; std::memcpy(&x, &b, 8); return x; }

inline double kernel_sin(double x, double y, int iy) {
	const double half = 0.5, S1 = -1.66666666666666324348e-01, S2 = 8.33333333332248946124e-03,
		S3 = -1.98412698298579493134e-04, S4 = 2.75573137070700676789e-06, S5 = -2.50507602534068634195e-08,
		S6 = 1.58969099521155010221e-10;
	const int32_t ix = hi(x) & 0x7fffffff;
	if (ix < 0x3e400000 && int(x) == 0) return x;
	const double z = x * x, v = z * x, r = S2 + z * (S3 + z * (S4 + z * (S5 + z * S6)));
	if (iy == 0) return x + v * (S1 + z * r);
	return x - ((z * (half * y - v * r) - y) - v * S1);
}

inline double kernel_cos(double x, double y) {
	const double one = 1.0, C1 = 4.16666666666666019037e-02, C2 = -1.38888888888741095749e-03,
		C3 = 2.48015872894767294178e-05, C4 = -2.75573143513906633035e-07, C5 = 2.08757232129817482790e-09,
		C6 = -1.13596475577881948265e-11;
	const int32_t ix = hi(x) & 0x7fffffff;
	if (ix < 0x3e400000 && int(x) == 0) return one;
	const double z = x * x, r = z * (C1 + z * (C2 + z * (C3 + z * (C4 + z * (C5 + z * C6)))));
	if (ix < 0x3FD33333) return one - (0.5 * z - (z * r - x * y));
	const double qx = ix > 0x3fe90000 ? 0.28125 : make(uint32_t(ix - 0x00200000), 0);
	const double hz = 0.5 * z - qx, a = one - qx;
	return a - (hz - (z * r - x * y));
}

// Argument reduction for |x| up to 2^19 * pi/2 (about 823,550). Returns false beyond that.
inline bool rem_pio2(double x, double *y, int *out) {
	const double half = 0.5, invpio2 = 6.36619772367581382433e-01, pio2_1 = 1.57079632673412561417e+00,
		pio2_1t = 6.07710050650619224932e-11, pio2_2 = 6.07710050630396597660e-11, pio2_2t = 2.02226624879595063154e-21,
		pio2_3 = 2.02226624871116645580e-21, pio2_3t = 8.47842766036889956997e-32;
	static const int32_t npio2_hw[] = {0x3FF921FB, 0x400921FB, 0x4012D97C, 0x401921FB, 0x401F6A7A, 0x4022D97C, 0x4025FDBB,
		0x402921FB, 0x402C463A, 0x402F6A7A, 0x4031475C, 0x4032D97C, 0x40346B9C, 0x4035FDBB, 0x40378FDB, 0x403921FB,
		0x403AB41B, 0x403C463A, 0x403DD85A, 0x403F6A7A, 0x40407E4C, 0x4041475C, 0x4042106C, 0x4042D97C, 0x4043A28C,
		0x40446B9C, 0x404534AC, 0x4045FDBB, 0x4046C6CB, 0x40478FDB, 0x404858EB, 0x404921FB};
	const int32_t hx = hi(x), ix = hx & 0x7fffffff;
	if (ix <= 0x3fe921fb) { y[0] = x; y[1] = 0; *out = 0; return true; }
	if (ix < 0x4002d97c) {
		if (hx > 0) {
			double z = x - pio2_1;
			if (ix != 0x3ff921fb) { y[0] = z - pio2_1t; y[1] = (z - y[0]) - pio2_1t; }
			else { z -= pio2_2; y[0] = z - pio2_2t; y[1] = (z - y[0]) - pio2_2t; }
			*out = 1;
		} else {
			double z = x + pio2_1;
			if (ix != 0x3ff921fb) { y[0] = z + pio2_1t; y[1] = (z - y[0]) + pio2_1t; }
			else { z += pio2_2; y[0] = z + pio2_2t; y[1] = (z - y[0]) + pio2_2t; }
			*out = -1;
		}
		return true;
	}
	if (ix > 0x413921fb) return false;
	double t = std::fabs(x);
	const int n = int(t * invpio2 + half);
	const double fn = double(n);
	double r = t - fn * pio2_1, w = fn * pio2_1t;
	if (n < 32 && ix != npio2_hw[n - 1]) {
		y[0] = r - w;
	} else {
		const int32_t j = ix >> 20;
		y[0] = r - w;
		int32_t i = j - ((hi(y[0]) >> 20) & 0x7ff);
		if (i > 16) {
			t = r;
			w = fn * pio2_2;
			r = t - w;
			w = fn * pio2_2t - ((t - r) - w);
			y[0] = r - w;
			i = j - ((hi(y[0]) >> 20) & 0x7ff);
			if (i > 49) {
				t = r;
				w = fn * pio2_3;
				r = t - w;
				w = fn * pio2_3t - ((t - r) - w);
				y[0] = r - w;
			}
		}
	}
	y[1] = (r - y[0]) - w;
	if (hx < 0) { y[0] = -y[0]; y[1] = -y[1]; *out = -n; }
	else *out = n;
	return true;
}

// Beyond 2^19 * pi/2, fdlibm switches to a multi-precision reduction. Angles that
// large have lost all useful precision anyway, so they are wrapped instead with
// fmod (exact in IEEE 754, so still identical everywhere). This differs from V8.
inline double wrap_large(double x) { return std::fmod(x, 6.283185307179586); }

} // namespace detail

inline double sin(double x) {
	using namespace detail;
	const int32_t ix = hi(x) & 0x7fffffff;
	if (ix <= 0x3fe921fb) return kernel_sin(x, 0, 0);
	if (ix >= 0x7ff00000) return x - x;
	double y[2];
	int n;
	if (!rem_pio2(x, y, &n)) return sin(detail::wrap_large(x));
	switch (n & 3) {
		case 0: return kernel_sin(y[0], y[1], 1);
		case 1: return kernel_cos(y[0], y[1]);
		case 2: return -kernel_sin(y[0], y[1], 1);
		default: return -kernel_cos(y[0], y[1]);
	}
}

inline double cos(double x) {
	using namespace detail;
	const int32_t ix = hi(x) & 0x7fffffff;
	if (ix <= 0x3fe921fb) return kernel_cos(x, 0);
	if (ix >= 0x7ff00000) return x - x;
	double y[2];
	int n;
	if (!rem_pio2(x, y, &n)) return cos(detail::wrap_large(x));
	switch (n & 3) {
		case 0: return kernel_cos(y[0], y[1]);
		case 1: return -kernel_sin(y[0], y[1], 1);
		case 2: return -kernel_cos(y[0], y[1]);
		default: return kernel_sin(y[0], y[1], 1);
	}
}

inline double atan(double x) {
	using namespace detail;
	static const double atanhi[] = {4.63647609000806093515e-01, 7.85398163397448278999e-01, 9.82793723247329054082e-01,
		1.57079632679489655800e+00};
	static const double atanlo[] = {2.26987774529616870924e-17, 3.06161699786838301793e-17, 1.39033110312309984516e-17,
		6.12323399573676603587e-17};
	static const double aT[] = {3.33333333333329318027e-01, -1.99999999998764832476e-01, 1.42857142725034663711e-01,
		-1.11111104054623557880e-01, 9.09088713343650656196e-02, -7.69187620504482999495e-02, 6.66107313738753120669e-02,
		-5.83357013379057348645e-02, 4.97687799461593236017e-02, -3.65315727442169155270e-02, 1.62858201153657823623e-02};
	const double one = 1.0, huge = 1.0e300;
	const int32_t hx = hi(x), ix = hx & 0x7fffffff;
	int id;
	if (ix >= 0x44100000) {
		if (ix > 0x7ff00000 || (ix == 0x7ff00000 && lo(x) != 0)) return x + x;
		return hx > 0 ? atanhi[3] + atanlo[3] : -atanhi[3] - atanlo[3];
	}
	if (ix < 0x3fdc0000) {
		if (ix < 0x3e400000 && huge + x > one) return x;
		id = -1;
	} else {
		x = std::fabs(x);
		if (ix < 0x3ff30000) {
			if (ix < 0x3fe60000) { id = 0; x = (2.0 * x - one) / (2.0 + x); }
			else { id = 1; x = (x - one) / (x + one); }
		} else if (ix < 0x40038000) {
			id = 2;
			x = (x - 1.5) / (one + 1.5 * x);
		} else {
			id = 3;
			x = -1.0 / x;
		}
	}
	const double z = x * x, w = z * z;
	const double s1 = z * (aT[0] + w * (aT[2] + w * (aT[4] + w * (aT[6] + w * (aT[8] + w * aT[10])))));
	const double s2 = w * (aT[1] + w * (aT[3] + w * (aT[5] + w * (aT[7] + w * aT[9]))));
	if (id < 0) return x - x * (s1 + s2);
	const double r = atanhi[id] - ((x * (s1 + s2) - atanlo[id]) - x);
	return hx < 0 ? -r : r;
}

inline double atan2(double y, double x) {
	using namespace detail;
	const double tiny = 1.0e-300, zero = 0.0, pi_o_4 = 7.8539816339744827900E-01, pi_o_2 = 1.5707963267948965580E+00,
		pi = 3.1415926535897931160E+00, pi_lo = 1.2246467991473531772E-16;
	const int32_t hx = hi(x), ix = hx & 0x7fffffff, hy = hi(y), iy = hy & 0x7fffffff;
	const uint32_t lx = lo(x), ly = lo(y);
	if ((uint32_t(ix) | ((lx | (0u - lx)) >> 31)) > 0x7ff00000u || (uint32_t(iy) | ((ly | (0u - ly)) >> 31)) > 0x7ff00000u)
		return x + y;
	if (((uint32_t(hx) - 0x3ff00000u) | lx) == 0) return atan(y);
	int m = int((uint32_t(hy) >> 31) | ((uint32_t(hx) >> 30) & 2u));  // the two signs (unsigned: no implementation-defined shift)
	if ((uint32_t(iy) | ly) == 0) {
		switch (m) {
			case 0: case 1: return y;
			case 2: return pi + tiny;
			default: return -pi - tiny;
		}
	}
	if ((uint32_t(ix) | lx) == 0) return hy < 0 ? -pi_o_2 - tiny : pi_o_2 + tiny;
	if (ix == 0x7ff00000) {
		if (iy == 0x7ff00000) {
			switch (m) {
				case 0: return pi_o_4 + tiny;
				case 1: return -pi_o_4 - tiny;
				case 2: return 3.0 * pi_o_4 + tiny;
				default: return -3.0 * pi_o_4 - tiny;
			}
		}
		switch (m) {
			case 0: return zero;
			case 1: return -zero;
			case 2: return pi + tiny;
			default: return -pi - tiny;
		}
	}
	if (iy == 0x7ff00000) return hy < 0 ? -pi_o_2 - tiny : pi_o_2 + tiny;
	const int k = (iy - ix) >> 20;
	double z;
	if (k > 60) {
		z = pi_o_2 + 0.5 * pi_lo;
		m &= 1;
	} else if (hx < 0 && k < -60) {
		z = 0.0;
	} else {
		z = atan(std::fabs(y / x));
	}
	switch (m) {
		case 0: return z;
		case 1: return -z;
		case 2: return pi - (z - pi_lo);
		default: return (z - pi_lo) - pi;
	}
}


// e^x (fdlibm e_exp.c, plus V8's exp(1) == Math.E).
inline double exp(double x) {
	using namespace detail;
	const double one = 1.0, huge = 1.0e+300, twom1000 = 9.33263618503218878990e-302,
		o_threshold = 7.09782712893383973096e+02, u_threshold = -7.45133219101941108420e+02,
		invln2 = 1.44269504088896338700e+00, P1 = 1.66666666666666019037e-01, P2 = -2.77777777770155933842e-03,
		P3 = 6.61375632143793436117e-05, P4 = -1.65339022054652515390e-06, P5 = 4.13813679705723846039e-08;
	static const double halF[2] = {0.5, -0.5};
	static const double ln2HI[2] = {6.93147180369123816490e-01, -6.93147180369123816490e-01};
	static const double ln2LO[2] = {1.90821492927058770002e-10, -1.90821492927058770002e-10};
	// V8 returns exactly Math.E here; plain fdlibm is one bit above it.
	if (x == 1.0) return 2.718281828459045;
	double hi_ = 0, lo_ = 0;
	int k = 0;
	uint32_t hx = uint32_t(hi(x));
	const int xsb = int((hx >> 31) & 1);
	hx &= 0x7fffffff;
	if (hx >= 0x40862E42) {
		if (hx >= 0x7ff00000) {
			if (((hx & 0xfffff) | lo(x)) != 0) return x + x;
			return xsb == 0 ? x : 0.0;
		}
		if (x > o_threshold) return huge * huge;
		if (x < u_threshold) return twom1000 * twom1000;
	}
	if (hx > 0x3fd62e42) {
		if (hx < 0x3FF0A2B2) {
			hi_ = x - ln2HI[xsb];
			lo_ = ln2LO[xsb];
			k = 1 - xsb - xsb;
		} else {
			k = int(invln2 * x + halF[xsb]);
			const double t = k;
			hi_ = x - t * ln2HI[0];
			lo_ = t * ln2LO[0];
		}
		x = hi_ - lo_;
	} else if (hx < 0x3e300000) {
		if (huge + x > one) return one + x;
	}
	const double t = x * x;
	const double c = x - t * (P1 + t * (P2 + t * (P3 + t * (P4 + t * P5))));
	if (k == 0) return one - ((x * c) / (c - 2.0) - x);
	double y = one - ((lo_ - (x * c) / (2.0 - c)) - hi_);
	// k * 2^20 added to the exponent bits, in unsigned arithmetic: a left shift of a negative int
	// is undefined before C++20, and this must give the same bits on every compiler
	if (k >= -1021) return make(uint32_t(hi(y)) + (uint32_t(k) << 20), lo(y));
	y = make(uint32_t(hi(y)) + (uint32_t(k + 1000) << 20), lo(y));
	return y * twom1000;
}

// Natural logarithm (fdlibm e_log.c).
inline double log(double x) {
	using namespace detail;
	const double ln2_hi = 6.93147180369123816490e-01, ln2_lo = 1.90821492927058770002e-10,
		two54 = 1.80143985094819840000e+16, Lg1 = 6.666666666666735130e-01, Lg2 = 3.999999999940941908e-01,
		Lg3 = 2.857142874366239149e-01, Lg4 = 2.222219843214978396e-01, Lg5 = 1.818357216161805012e-01,
		Lg6 = 1.531383769920937332e-01, Lg7 = 1.479819860511658591e-01;
	int32_t hx = hi(x);
	const uint32_t lx = lo(x);
	int k = 0;
	if (hx < 0x00100000) {
		if (((hx & 0x7fffffff) | lx) == 0) return -INFINITY;
		if (hx < 0) return NAN;
		k -= 54;
		x *= two54;
		hx = hi(x);
	}
	if (hx >= 0x7ff00000) return x + x;
	k += (hx >> 20) - 1023;
	hx &= 0x000fffff;
	int32_t i = (hx + 0x95f64) & 0x100000;
	x = make(uint32_t(hx | (i ^ 0x3ff00000)), lo(x));
	k += (i >> 20);
	const double f = x - 1.0;
	if ((0x000fffff & (2 + hx)) < 3) {
		if (f == 0.0) {
			if (k == 0) return 0.0;
			const double dk = double(k);
			return dk * ln2_hi + dk * ln2_lo;
		}
		const double R = f * f * (0.5 - 0.33333333333333333 * f);
		if (k == 0) return f - R;
		const double dk = double(k);
		return dk * ln2_hi - ((R - dk * ln2_lo) - f);
	}
	const double s = f / (2.0 + f), dk = double(k), z = s * s;
	i = hx - 0x6147a;
	const double w = z * z;
	const int32_t j = 0x6b851 - hx;
	const double t1 = w * (Lg2 + w * (Lg4 + w * Lg6)), t2 = z * (Lg1 + w * (Lg3 + w * (Lg5 + w * Lg7)));
	i |= j;
	const double R = t2 + t1;
	if (i > 0) {
		const double hfsq = 0.5 * f * f;
		if (k == 0) return f - (hfsq - s * (hfsq + R));
		return dk * ln2_hi - ((hfsq - (s * (hfsq + R) + dk * ln2_lo)) - f);
	}
	if (k == 0) return f - s * (f - R);
	return dk * ln2_hi - ((s * (f - R) - dk * ln2_lo) - f);
}

// sqrt(a*a + b*b) without overflow, computed the way V8's Math.hypot does.
inline double hypot(double a, double b) {
	a = std::fabs(a);
	b = std::fabs(b);
	if (std::isinf(a) || std::isinf(b)) return INFINITY;
	const double m = std::fmax(a, b);
	if (std::isnan(m)) return NAN;
	if (m == 0) return 0;
	const double x = a / m, y = b / m;
	return std::sqrt(x * x + y * y) * m;
}

} // namespace current::dmath
