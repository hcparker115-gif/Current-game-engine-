# API stability and versions

The Current has one version number for all three parts, kept in [`VERSION`](../VERSION) and listed in
[`CHANGELOG.md`](../CHANGELOG.md). This page says what a version promises, what counts as public, and how the
promise is checked.

## What is public

Everything in [`api/surface.txt`](../api/surface.txt), and nothing else. `tools/api_surface.py` generates the file
from the code:

| Part | Public |
|---|---|
| Current Native | Every class, method, argument, default, property, signal and constant in `native/doc_classes/*.xml`. `tools/api_docs.py --check` proves the XML matches the compiled bindings. |
| Current Kit | In each `class_name` script: functions, variables, signals, constants and enums whose names don't start with `_`, plus `_` methods whose doc comment starts with `Virtual.` (the override points, such as `BTNode._tick`). |
| Current AI | Every MCP tool's name and parameters, with their types and which are optional. Tools marked experimental are listed too (as `ai experimental-tool`), but are not covered: see below. |
| Behaviour | The recorded results in `native/tests/determinism_expected.txt` and `dmath_expected.txt`. The same inputs give the same bits on every platform; a change that alters those bits is a breaking change, even if no signature moved. |

Also covered, by the rules below but not by the generated file:

- **Saves:** `SaveFile` loads every file an older version of The Current wrote.
- **Godot versions:** the supported range is Godot 4.5 to 4.7. Dropping a version is a breaking change.
- **Tool results:** a Current AI tool result can gain fields in any release. Removing or renaming a field is a
  breaking change.

Not public:

- the C++ core in `native/src/core` (headers included);
- `_`-prefixed GDScript that isn't marked `Virtual.`;
- anything under `tests/` or `tools/`;
- the showcase.

These can change in any release.

## What a version number promises

Versions are `MAJOR.MINOR.PATCH`.

| | Before 1.0 (now) | From 1.0 |
|---|---|---|
| Patch (0.2.0 → 0.2.1) | Fixes only. Nothing public changes. | Same. |
| Minor (0.2 → 0.3) | Additions, and breaking changes, each listed under **Breaking** in the changelog with what to change. | Additions only. |
| Major | — | Breaking changes, each listed with what to change. |

From 1.0, anything to be removed is first deprecated for at least one minor release: its docs say so and it calls
`push_warning` once.

## How it is checked

CI runs these on every push:

```bash
GODOT=/path/to/godot tools/api_surface.py
```

```bash
tools/release.py check
```

`api_surface.py` compares the code with `api/surface.txt`:

- **A line removed or changed is a breaking change.** It fails unless `VERSION` has had a breaking bump since the
  file was recorded (major, or minor while 0.x).
- **A line added is an addition.** It fails until the file is updated.
- **A tool that gains optional parameters**, with every existing parameter unchanged, is an addition, not a
  breaking change: existing calls keep working.
- **An experimental line** (`ai experimental-tool ...`) can change or disappear in any release. The check still
  lists the change so it shows up in review, and `--update` records it without a version bump.

So every change to the public surface shows up in review as a diff of `api/surface.txt`. To accept a change, run
`tools/api_surface.py --update`, which refuses breaking changes without the bump.

`release.py check` confirms that `VERSION`, the copies of it in Current AI and `CHANGELOG.md` agree.

## Experimental

Some Current AI tools are marked experimental: their description starts with "(Experimental)" and their
`tools/list` entry has `"_meta": {"thecurrent/experimental": true}`. They are the Phase II tools (`spatial`, `view`, `changeset`,
`check`) and the 3D helper ops of `edit` (`snap`, `align`, `distribute`, `frame`, `bake_navigation`). They can
change shape, change results or be removed in any release, including a patch, until a release notes them as
stable. Build on them, but expect to adjust.

## Making a release

Set the new version everywhere it is kept:

```bash
tools/release.py set 0.3.0
```

Then:

1. Move the changelog's **Unreleased** notes under `## 0.3.0 (date)`.
2. Run `tools/api_surface.py --update` and commit.
3. Tag the commit, `git tag v0.3.0 && git push origin v0.3.0`.

The tag starts `.github/workflows/release.yml`. It checks the tag against `VERSION`, builds Current Native for
every platform in its `.gdextension`, debug and release:

- Windows, macOS and Linux
- web, with and without threads
- Android arm64 and x86_64
- iOS arm64

It then packages `current_ai`, `current_native` and `current_kit` as zips with `addons/<name>/` at the top, and
publishes a GitHub release. The release notes are that version's changelog section, with `SHA256SUMS` attached.
`tools/release.py package --strict` refuses to package if any platform is missing.

## C#

None of The Current is written in C#. C# code can still use it, untyped, through Godot's dynamic API:

- `ClassDB.Instantiate("CrowdSim")`, then `Call`, `Get` and `Set`;
- `GD.Load<GDScript>(...).New()` for Kit classes.

So there is no C# compile check: there would be nothing of ours to compile. Current AI writes `.cs` files without
compile-checking them and says so in every result; see [ai/README.md](../ai/README.md#c). If C# wrappers are ever
added, they get a `dotnet build` job in CI in the same change.
