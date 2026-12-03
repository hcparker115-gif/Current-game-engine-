// Tests for src/core/perf.h: the statistics and the JSON the CI gate reads.
#include "perf.h"

#include <cmath>
#include <cstdio>
#include <string>

using namespace current;

static int failures = 0, checks = 0;
#define CHECK(c) do { checks++; if (!(c)) { failures++; std::printf("FAIL %s:%d %s\n", __FILE__, __LINE__, #c); } } while (0)

int main() {
	perf::Stats e = perf::summarize({});
	CHECK(e.samples == 0 && e.mean == 0);

	perf::Stats s = perf::summarize({5, 1, 4, 2, 3});
	CHECK(s.samples == 5);
	CHECK(s.mean == 3 && s.p50 == 3 && s.min == 1 && s.max == 5);
	CHECK(s.p95 == 5);

	std::vector<double> v;
	for (int i = 1; i <= 100; i++) v.push_back(i);
	perf::Stats h = perf::summarize(v);
	CHECK(h.p50 == 51 || h.p50 == 50);
	CHECK(h.p95 == 95 || h.p95 == 96);

	// Scaling: --quick runs a fifth of the samples, never zero.
	perf::Run q(0.2);
	int calls = 0;
	q.warmup(10, [&] { calls++; });
	q.measure(10, [&] { calls++; });
	CHECK(calls == 4 && q.samples().size() == 2);
	perf::Run tiny(0.2);
	tiny.measure(1, [] {});
	CHECK(tiny.samples().size() == 1);

	perf::Suite suite("unit");
	suite.add("a", [](perf::Run &r) { r.items(10); r.measure(3, [] {}); });
	suite.add("b/x", [](perf::Run &r) { r.measure(2, [] {}); });
	auto all = perf::run(suite);
	CHECK(all.size() == 2 && all[0].stats.samples == 3 && all[0].items == 10 && all[1].stats.samples == 2);
	auto only = perf::run(suite, "b/");
	CHECK(only.size() == 1 && only[0].name == "b/x");

	perf::Result r{"s\"q", "c\\d\n", {}, 7};
	r.stats = perf::summarize({1.5});
	const std::string j = perf::to_json(r);
	CHECK(j.find("\"suite\":\"s\\\"q\"") != std::string::npos);
	CHECK(j.find("\"case\":\"c\\\\d\"") != std::string::npos);
	CHECK(j.find("\"p50_ms\":1.500000") != std::string::npos);
	CHECK(j.find("\"items\":7") != std::string::npos);

	std::printf("%d checks, %d failed\n", checks, failures);
	return failures ? 1 : 0;
}
