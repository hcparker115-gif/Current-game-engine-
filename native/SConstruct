#!/usr/bin/env python
# Forge native module. `scons` builds the GDExtension into addons/forge/bin/;
# `scons tests` builds and runs the engine-free unit tests and benchmark.
import os

env = SConscript("godot-cpp/SConstruct")

core_sources = Glob("src/core/*.cpp")
godot_sources = Glob("src/godot/*.cpp")
env.Append(CPPPATH=["src/core", "src/godot"])

suffix = env["suffix"]
lib = env.SharedLibrary(f"addons/forge/bin/libforge{suffix}{env['SHLIBSUFFIX']}", core_sources + godot_sources)
Default(lib)

# Engine-free tests: plain C++, no Godot needed.
test_env = Environment(CXX=env["CXX"], CXXFLAGS=["-std=c++17", "-O2", "-Wall", "-Wextra", "-pthread"], LINKFLAGS=["-pthread"], CPPPATH=["src/core"])
core_objs = [test_env.Object(f"build/obj/{os.path.splitext(os.path.basename(str(s)))[0]}", s) for s in core_sources]
test_bin = test_env.Program("build/test_crowd", ["tests/test_crowd.cpp"] + core_objs)
bench_bin = test_env.Program("build/bench_crowd", ["tests/bench_crowd.cpp"] + core_objs)
run_tests = test_env.Command("build/.tests_passed", test_bin, "$SOURCE && touch $TARGET")
Alias("tests", [run_tests, bench_bin])
