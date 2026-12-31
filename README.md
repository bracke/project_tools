# project_tools

Small reusable Ada helpers for project-local check programs.

This crate intentionally provides low-level building blocks only: text searches, filesystem predicates, reusable requirement checks, release-check wrappers, Alire manifest checks, raw file prefix checks, simple file appends, generated-artifact comparison, optional-tool resolution, and process execution in a selected directory. Release policy, project layout, and test-suite expectations stay in each consuming project.

## Build

```sh
alr build
```

## Tests

The AUnit test suite lives in `tests`.

```sh
cd tests
alr build
./bin/project_tools_tests
cd ..
alr test
```

## Release Verification

Run these checks before every project_tools release:

```sh
alr build --validation -- -f
(cd tests && alr build --validation -- -f)
(cd public_api_smoke && alr build --validation -- -f)
alr build
alr exec -- gnatprove -P project_tools.gpr --level=0 --mode=check
alr test
cd tests
alr build
./bin/project_tools_tests
cd ..
cd public_api_smoke
alr build
./bin/project_tools_public_api_smoke
cd ..
cd tools
alr build
cd ..
tools/bin/check_all
```

The GNATprove legality check enforces SPARK legality for enabled units such as the pure `Project_Tools.Text` helpers. See `docs/SPARK.md` for the proof scope.

## Public API Smoke Test

`public_api_smoke` is a tiny crate that depends on `project_tools` through a local Alire pin and imports the public facade and child packages like an external consumer.

```sh
cd public_api_smoke
alr build
```

## API Documentation

GNATdoc configuration lives in `docs/api.gpr`.

```sh
cd docs
gnatdoc -P api.gpr -O api
```

Generated HTML goes under `docs/api/`; it is documentation output, not part of the normal build.

## Intended Use

Use this crate from repository-local tools such as release checkers, AUnit-suite
checkers, documentation checkers, source-staging helpers, or Ada source hygiene
checks when they need common filesystem, text, manifest, source-scanning, or
process operations. Keep project-specific policy in the consuming crate: this
crate should not know which crates a product releases, which README wording a
project requires, or which command sequence makes a release valid. The
`check_generated_artifacts` and `optional_tool` Ada executables (built from
`tools/src/check_generated_artifacts.adb` and `tools/src/optional_tool.adb`)
provide shared mechanics while the consuming project supplies its own generator
command, artifact list, and smoke checks. These replace the former shell
scripts so the tooling stays Ada-only, a discipline enforced by the
project_tools release checklist itself.

The generator is a single executable with literal arguments. Use `@output`
as a separate argument for the temporary directory. The former `"$1"`
placeholder also works. Shell operators are unsupported.

```sh
# Resolve an optional tool; strict mode (CI=true or
# PROJECT_TOOLS_OPTIONAL_STRICT=1 or BACKUP_COMPLETION_STRICT=1) fails when the
# tool is missing, otherwise it is reported as skipped.
tools/bin/optional_tool fish "backup fish completion smoke"

# Regenerate artifacts into a temp dir and
# byte-compare each PATH against its regenerated counterpart.
tools/bin/check_generated_artifacts "catalogs up to date" \
  'cldr_to_catalog --out @output' share/foo.catalog share/bar.catalog
```

## Packages

`Project_Tools.Text` contains small string and text-file helpers: substring search, non-overlapping count, and reading a text file into an unbounded string.

`Project_Tools.Files` contains filesystem predicates, requirement checks, raw file reading, prefix checks, filtered tree copying, release source tree copying, and append helpers. Use `Name_List` for simple directory-entry names and `Path_List` for full filesystem paths.

Use `Project_Tools.Processes.Split_Arguments` for quoted literal argument lists.
It preserves empty arguments and rejects shell operators and expansions.
Pass paths and other dynamic values directly as vector elements.

`Project_Tools.Processes` contains wrappers around `GNAT.OS_Lib.Spawn` for running a program in a selected directory, either failing the current tool or returning the child status.

`Project_Tools.Packaging` builds an application's installers from the staged
tree its archive is made from: a `.deb` and an `.rpm` (through nfpm), a macOS
`.app` in a `.dmg` carrying its Homebrew libraries and MoltenVK, and a Windows
setup program (through Inno Setup). It runs the platforms' own tools without a
shell and raises `Packaging_Error` naming the step that failed; the
application's names, texts and extra files come from the caller's tools crate.

`Project_Tools.Ada_Source` contains Ada identifier/reserved-word helpers,
public-spec GNATdoc tag enforcement, allowed-with-clause checks, and reusable
source-token scans for check programs. `First_Source_File_With_Code_Token`
walks `.ads` and `.adb` files, skips caller-provided directory names, and
ignores comments and string literals when looking for forbidden code tokens.

`Project_Tools.AUnit_Checks` contains AUnit suite metrics, split-suite
structure checks, and registration/documentation inventory checks for test
package sets.

`Project_Tools.Gcov` contains reusable gcov summary parsing and minimum
line-coverage threshold checks. It expects callers to choose and run the gcov
commands appropriate for their project layout.

`Project_Tools.Lanes` lets a gate run fewer lanes: `Selected` answers whether
`--only` names a lane, `Fingerprint` digests the files a lane reads so a gate can
skip a lane whose inputs did not change since it passed (`Passed_Before`,
`Record_Pass`, `Forget_Pass`; `--fresh` turns skipping off), and
`Run_Side_By_Side` runs independent programs at the same time and prints each
one's output in order. Which lanes exist and what they read stay the caller's.

`Project_Tools.Release_Checks` contains root-relative release assertion wrappers
for check programs, absolute installed-artifact checks, GPR main inventory
checks, and a `Run` rename for process steps.

`Project_Tools.Test_Fixtures` contains reusable AUnit/test fixture helpers,
including temporary-directory lifecycle utilities and deterministic seed-based
text generation for property-style and fuzz-style tests.

`Project_Tools.Tree_Checks` contains recursive tree hygiene checks, including
generated Python artifact checks, forbidden-token checks, and non-empty
generated `.stderr` log rejection with an option for benign GNAT package-spec
messages. It also includes a generic forbidden entry/suffix scan for staged
release trees.

`Project_Tools.Alire_Manifests` is the stable facade for Alire manifest helpers. It is backed by two child packages:

- `Project_Tools.Alire_Manifests.Validation` for manifest and staged-source checks.
- `Project_Tools.Alire_Manifests.Staging` for copying manifests, build overlays, dependency manifests, and publish/build manifest swaps.

Consumers should normally use the facade package unless they have a reason to depend on only the validation or staging half.

## Examples

Check a release manifest template:

```ada
Project_Tools.Alire_Manifests.Require_No_Local_Pins
  ("alire.release.toml", Quiet => True);
Project_Tools.Alire_Manifests.Require_Release_Dependencies
  ("alire.release.toml",
   [Ada.Strings.Unbounded.To_Unbounded_String ("dep_a"),
    Ada.Strings.Unbounded.To_Unbounded_String ("dep_b")],
   Quiet => True);
```

Copy a release source tree while skipping build artifacts:

```ada
Project_Tools.Files.Copy_Release_Source_Tree
  (".",
   "/tmp/example-release",
   [Ada.Strings.Unbounded.To_Unbounded_String ("obj"),
    Ada.Strings.Unbounded.To_Unbounded_String ("bin")],
   [Ada.Strings.Unbounded.To_Unbounded_String ("alire.lock")],
   Quiet => True);
```

Run a command and inspect the status:

```ada
Status := Project_Tools.Processes.Run_Status
  (Label   => "build staged crate",
   Dir     => "/tmp/example-release",
   Program => Alr_Path,
   Args    => Build_Args,
   Quiet   => True);
```

The overload that also returns captured output reports a deterministic nonzero
status with empty output when the program cannot be spawned, and always restores
the caller's working directory.

## Failure Behavior

Requirement helpers report a diagnostic unless `Quiet` is true, set the process exit status to failure, and raise `Program_Error`. Callers that intentionally test failure paths should catch `Program_Error` and reset the exit status before continuing.

## License

MIT OR Apache-2.0 WITH LLVM-exception

## Build output hygiene

Build with Alire and set GPR `Object_Dir`, `Exec_Dir` and `Library_Dir`
explicitly. Keep generated files under ignored output directories such as
`obj/`, `bin/` and `lib/`. Run gcov with `-n` for summary-only checks.
For detailed coverage, run it from a dedicated directory under `obj/`.

For a standalone diagnostic in a simple crate with sources in `src/`,
use the crate's Alire toolchain and direct both object and executable output
to a scratch directory. Use a dedicated importing GPR project for crates
with additional dependencies or platform-specific switches.

```sh
mkdir -p obj/probes
alr exec -- gnatmake -gnat2022 -Isrc -D obj/probes -o obj/probes/probe /tmp/probe.adb
```

A standalone semantic check (`-gnatc`) still creates a GNAT library
information file. Set the object filename to direct that file too.

```sh
mkdir -p obj/analysis
alr exec -- gcc -c -gnatc -gnat2022 -Isrc -o obj/analysis/probe.o /tmp/probe.adb
```

Build the checker with `alr --chdir tools build` from project_tools.
From a sibling checkout, list the source and crate roots to inspect directly,
including ignored files. Only name directories that exist.

```sh
../project_tools/tools/bin/check_build_outputs . tests tools
../project_tools/tools/bin/check_build_outputs --tracked .
```

The second command also scans the files present in the checkout listed by
`git ls-files`, including nested output directories. It checks
ignored files beside each tracked nested `alire.toml` as well. It requires Git.
Pass multiple checkout paths to audit sibling projects in one invocation.
Both modes report compiler objects, GNAT binder files, libraries, coverage
output and native executables and return failure on a match. They leave the
files in place. The default scan is shallow so ordinary build directories
can coexist with the sources. Repositories shipping prebuilt binaries should
scope the check to directories where these files are forbidden.
