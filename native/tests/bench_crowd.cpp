// Crowd core benchmark on a Sentinel-Rise-sized map (60x34, ~18% ruins).
// Prints mean and p95 per fixed step for each crowd size.
#include "crowd.h"

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <vector>
#include <atomic>
#include <thread>
#include <functional>

using namespace current;

int main(int argc, char **argv) {
	std::vector<int> sizes = {1000, 2000, 5000, 10000, 20000, 50000};
	int threads = 1;
	if (argc > 1) {
		threads = std::atoi(argv[1]);
	}
	if (argc > 2) {
		sizes.clear();
		for (int i = 2; i < argc; i++) sizes.push_back(std::atoi(argv[i]));
	}
	std::printf("threads: %d\n", threads);
	const int W = 60, H = 34;
	const float T = 32.0f;
	std::printf("%8s %10s %10s %12s\n", "agents", "mean ms", "p95 ms", "ns/agent");
	for (int n : sizes) {
		Crowd c;
		c.seed(7);
		if (threads > 1) {
			c.set_parallel([threads](int count, const std::function<void(int)> &fn) {
				std::atomic<int> next{0};
				std::vector<std::thread> ts;
				for (int t = 0; t < threads; t++)
					ts.emplace_back([&] { for (int k; (k = next.fetch_add(1)) < count;) fn(k); });
				for (auto &t : ts) t.join();
			});
		}
		GridField &g = c.grid();
		g.resize(W, H, T);
		std::vector<uint8_t> b(W * H, 0);
		srand(1);
		for (int i = 0; i < W * H; i++) {
			int x = i % W;
			if (x > 12 && x < W - 3 && rand() % 100 < 18) b[i] = 1;
		}
		g.set_blocked(b);
		std::vector<int32_t> goal;
		for (int y = 15; y < 19; y++)
			for (int x = 5; x < 11; x++) goal.push_back(y * W + x);
		g.set_goal(goal);
		g.rebuild();
		c.set_goal_rect({5 * T, 15 * T}, {6 * T, 4 * T});
		c.set_recycle(true, {(W - 12) * T, 1 * T}, {10 * T, (H - 2) * T});
		CrowdKind k;
		k.speed = 2.1f;
		k.radius = 0.32f;
		c.add_kind(k);
		std::vector<CrowdTarget> targets;
		for (int s = 0; s < 30; s++) targets.push_back({int64_t(s + 1), TARGET_SOLDIER, {(14 + s % 6) * T, (8 + s) * T * 0.5f}, {0, 0}, 13});
		c.set_targets(targets);
		c.set_frozen(true);
		int placed = 0;
		while (placed < n) {
			int x = 16 + rand() % (W - 18), y = 1 + rand() % (H - 2);
			if (b[y * W + x] || g.distance(y * W + x) >= GridField::UNREACHABLE) continue;
			c.spawn(0, g.center_of(y * W + x), 14, 5, 0.9f, false);
			placed++;
		}
		for (int s = 0; s < 60; s++) c.step(Crowd::FIXED_DT);  // warm up / spread
		std::vector<double> ms;
		for (int s = 0; s < 300; s++) {
			auto t0 = std::chrono::steady_clock::now();
			c.step(Crowd::FIXED_DT);
			ms.push_back(std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count());
			c.attacks().clear();
		}
		std::sort(ms.begin(), ms.end());
		double mean = 0;
		for (double v : ms) mean += v;
		mean /= ms.size();
		std::printf("%8d %10.3f %10.3f %12.1f\n", n, mean, ms[ms.size() * 95 / 100], mean * 1e6 / n);
	}
	return 0;
}
