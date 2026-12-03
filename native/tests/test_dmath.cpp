// Tests for the deterministic maths kit (src/core/dmath.h, src/core/drandom.h).
//
//   test_dmath FILE     compare with FILE (tests/dmath_expected.txt), recorded from
//                       V8 by tests/dmath_oracle.js: bit-for-bit, 200,000 inputs
//                       per function
#include "dmath.h"
#include "drandom.h"

#include <cmath>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <map>
#include <sstream>
#include <string>
#include <vector>

using namespace current;

static int failed = 0, checks = 0;
#define CHECK(cond, msg)                                       \
	do {                                                       \
		checks++;                                              \
		if (!(cond)) {                                         \
			failed++;                                          \
			std::printf("FAIL %s:%d %s\n", __FILE__, __LINE__, msg); \
		}                                                      \
	} while (0)

namespace {

const int N = 200000;
uint64_t s = 0x2545f4914f6cdd1dull;
uint64_t next() {  // splitmix64, as in dmath_oracle.js
	s += 0x9e3779b97f4a7c15ull;
	uint64_t z = s;
	z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ull;
	z = (z ^ (z >> 27)) * 0x94d049bb133111ebull;
	return z ^ (z >> 31);
}
double unit() { return double(next() >> 11) * 0x1p-53; }
double from_bits(uint64_t b) { double d; std::memcpy(&d, &b, 8); return d; }
double input(int kind) {
	const double u = unit();
	switch (kind % 6) {
		case 0: return -4 + 8 * u;
		case 1: return -1000 + 2000 * u;
		case 2: return -800000 + 1600000 * u;
		case 3: return (u - 0.5) * 0x1p-20;
		case 4: {
			uint64_t b = next();
			b &= ~(0x7ffull << 52);
			b |= uint64_t(900 + next() % 143) << 52;
			return from_bits(b);
		}
		default: return -750 + 1460 * u;
	}
}

struct Fnv {
	uint64_t h = 0xcbf29ce484222325ull;
	void put(double v) {
		uint64_t b;
		if (std::isnan(v)) b = 0x7ff8000000000000ull;
		else std::memcpy(&b, &v, 8);
		for (int i = 0; i < 64; i += 8) { h ^= (b >> i) & 0xff; h *= 0x100000001b3ull; }
	}
	std::string hex() const { char o[17]; std::snprintf(o, sizeof o, "%016llx", (unsigned long long)h); return o; }
};

std::map<std::string, std::string> compute() {
	const double PI = 3.141592653589793;
	const std::vector<double> special = {0.0, -0.0, 1, -1, 0.5, PI, -PI, PI / 2, PI / 4, 1e-300, 5e-324, -5e-324, 709.78,
		-745.1, 710, 1e300, INFINITY, -INFINITY, NAN, 524288 * PI / 2 - 1, 3.0, 0.75, 1.25, 2.4375};
	std::vector<double> xs = special, ys(special.rbegin(), special.rend());
	for (int i = 0; i < N; i++) xs.push_back(input(i));
	for (int i = 0; i < N; i++) ys.push_back(input(i + 3));
	auto small = [](double (*f)(double)) { return [f](double x) { return std::fabs(x) < 800000 ? f(x) : 0.0; }; };
	std::map<std::string, std::string> out;
	auto run1 = [&](const char *name, auto f) { Fnv h; for (double x : xs) h.put(f(x)); out[name] = h.hex(); };
	run1("sin", small(dmath::sin));
	run1("cos", small(dmath::cos));
	run1("atan", [](double x) { return dmath::atan(x); });
	run1("exp", [](double x) { return dmath::exp(x); });
	run1("log", [](double x) { return dmath::log(std::fabs(x)); });
	Fnv a2, hy;
	for (size_t i = 0; i < xs.size(); i++) { a2.put(dmath::atan2(ys[i], xs[i])); hy.put(dmath::hypot(ys[i], xs[i])); }
	out["atan2"] = a2.hex();
	out["hypot"] = hy.hex();
	Fnv mb;
	for (double seed : {1.0, 42.0, 123456789.0, 4294967295.0}) {
		Mulberry32 r(seed);
		for (int i = 0; i < 10000; i++) mb.put(r());
	}
	out["mulberry32"] = mb.hex();
	return out;
}

void test_pcg32() {
	// Reference output of pcg32-demo: pcg32_srandom_r(&rng, 42u, 54u).
	Rng r(42, 54);
	const uint32_t want[] = {0xa15c02b7, 0x7b47f409, 0xba1d3330, 0x83d2f293, 0xbfa4784b, 0xcbed606e};
	bool ok = true;
	for (uint32_t w : want) ok &= r.next_u32() == w;
	CHECK(ok, "PCG32 matches the reference implementation");

	Rng a(7), b(7);
	for (int i = 0; i < 1000; i++) a.next_u32();
	b.advance(1000);
	CHECK(a.state == b.state, "advance(n) equals n draws");

	Rng c(1);
	bool in_range = true, saw_lo = false, saw_hi = false;
	for (int i = 0; i < 20000; i++) {
		const int64_t v = c.range(-3, 3);
		in_range &= v >= -3 && v <= 3;
		saw_lo |= v == -3;
		saw_hi |= v == 3;
	}
	CHECK(in_range && saw_lo && saw_hi, "range() is inclusive and stays in bounds");
	CHECK(c.range(5, 5) == 5 && c.below(0) == 0, "degenerate ranges");
	bool swapped = true;
	for (int i = 0; i < 100; i++) { const int64_t v = c.range(10, -10); swapped &= v >= -10 && v <= 10; }
	CHECK(swapped, "range() accepts reversed bounds");
	double lo = 1, hi = 0, sum = 0;
	for (int i = 0; i < 100000; i++) { const double d = c.next_double(); lo = std::fmin(lo, d); hi = std::fmax(hi, d); sum += d; }
	CHECK(lo >= 0 && hi < 1 && std::fabs(sum / 100000 - 0.5) < 0.01, "next_double() is uniform in [0, 1)");
	int counts[6] = {};
	for (int i = 0; i < 60000; i++) counts[c.below(6)]++;
	bool flat = true;
	for (int k : counts) flat &= std::abs(k - 10000) < 500;
	CHECK(flat, "below(6) is unbiased");
	Rng s1(99, 1), s2(99, 2);
	CHECK(s1.next_u32() != s2.next_u32(), "streams differ");
}

void test_hash_and_step() {
	CHECK(hash32(1) != hash32(2) && hash32(5) == hash32(5), "hash32 is a pure function");
	CHECK(hash01(1, 2, 3) == hash01(1, 2, 3) && hash01(1, 2, 3) != hash01(1, 2, 4), "hash01 depends on every input");
	bool unit_range = true;
	for (uint64_t i = 0; i < 10000; i++) { const double v = hash01(i); unit_range &= v >= 0 && v < 1; }
	CHECK(unit_range, "hash01 is in [0, 1)");

	FixedStep f(0.25, 4);
	CHECK(f.advance(0.625) == 2 && f.carry == 0.125, "whole steps, remainder carried");
	CHECK(f.advance(0.125) == 1 && f.carry == 0.0, "carried time completes a step");
	CHECK(f.advance(10.0) == 4 && f.dropped > 8.9 && f.carry == 0.0, "at most max_steps; the rest is dropped and counted");
	CHECK(f.advance(-1) == 0 && f.advance(NAN) == 0, "negative or NaN time is ignored");
	FixedStep g(0.25);
	g.advance(0.3125);
	CHECK(g.alpha() == 0.25, "alpha() is the fraction to the next step");
}

void test_large_angles() {
	// Beyond fdlibm's fast reduction the kit wraps with fmod: still bounded and repeatable.
	bool ok = true;
	for (double x : {1e6, -3.5e7, 1e15, 1e300}) {
		const double a = dmath::sin(x), b = dmath::cos(x);
		ok &= a >= -1 && a <= 1 && b >= -1 && b <= 1 && a == dmath::sin(x) && std::fabs(a * a + b * b - 1) < 1e-9;
	}
	CHECK(ok, "sin and cos of huge angles stay on the unit circle");
	CHECK(std::isnan(dmath::sin(INFINITY)) && std::isnan(dmath::log(-1.0)) && dmath::log(0.0) == -INFINITY, "edge values");
}

} // namespace

int main(int argc, char **argv) {
	test_pcg32();
	test_hash_and_step();
	test_large_angles();
	if (argc >= 2) {
		std::ifstream f(argv[1]);
		std::map<std::string, std::string> want;
		std::string name, hash;
		while (f >> name >> hash) want[name] = hash;
		CHECK(!want.empty(), "expected file is readable");
		const auto got = compute();
		for (auto &[k, v] : want) {
			const auto it = got.find(k);
			const bool same = it != got.end() && it->second == v;
			char msg[128];
			std::snprintf(msg, sizeof msg, "%s matches V8 bit for bit over %d inputs", k.c_str(), N + 24);
			CHECK(same, msg);
			if (!same) std::printf("  %s: want %s, got %s\n", k.c_str(), v.c_str(), it == got.end() ? "-" : it->second.c_str());
		}
	}
	std::printf("%d checks, %d failed\n", checks, failed);
	return failed ? 1 : 0;
}
