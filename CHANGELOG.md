# Changelog

Notable changes to project_tools. Format follows [Keep a Changelog](https://keepachangelog.com/1.1.0/);
versioning follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

`alire.toml` says `0.1.0` and no tag exists, so the consumers that depend on
this crate depend on a **commit**: adash, hostkit and the rest pin it by path.
Until there is a tag, that commit is the version, and a consumer's release has
to record which one it was verified against.

This file starts where it was written rather than reconstructing fifty commits;
what came before is in `git log`, where each message says what changed and why.

## [Unreleased]

### Added

- `Project_Tools.Lanes`: choosing a gate's lanes with `--only`, skipping a
  lane while the fingerprint of its inputs is the one it last passed with
  (`--fresh` runs it anyway), and running independent lanes side by side.
- `Project_Tools.Lanes.Run_Lanes`, `Unchanged` and `Remember`, so a gate lists
  its lanes and the helpers choose, skip, run side by side, report and record
  them; `Run_Side_By_Side` can print only the failed jobs' output.
- `tools/bin/check_all` takes `--only` and `--fresh`; the proof and test steps
  are skipped while their inputs are unchanged.

### Fixed

- `Project_Tools.Gcov.Parse_Lines_Executed_Output` no longer credits gcov's
  closing overall "Lines executed:" line, which follows no "File" line, to the
  last file read. With a prefix that accepted that file, the whole run's total
  was added a second time; each file now contributes only the first
  "Lines executed:" line after its "File" line. Output with no "File" lines is
  still summed line by line.
  A last file with no executable lines does not take the total either; that
  made a coverage gate fail now and then, by the order the files were listed in.
- `Project_Tools.Packaging` runs `hdiutil` up to five times, pausing longer
  each time, before it gives up: on a busy Mac it fails now and then with
  "Resource busy" while the disk-image service is still busy, and the same
  command then succeeds. One such failure had stopped a release's `.dmg`.
- The `.dmg`'s writable image is attached and detached by its disk device
  (`/dev/diskN`), and a detach that fails is tried again with `-force`. A
  detach could unmount the volume and still fail to eject the disk with
  "Resource busy", after which retrying by mount point only found the mount
  point gone.

### Added

- **`Project_Tools.Packaging`**: installers for an application from the staged
  tree its archive is made from -- `Build_Linux_Packages` (a .deb and an .rpm
  through nfpm, installing under `/opt/PROGRAM` with `/usr/bin/PROGRAM` a link,
  the .deb's dependencies from dpkg-shlibdeps and the .rpm's by soname),
  `Build_Mac_Disk_Image` (an ad-hoc-signed `.app` in a `.dmg`, carrying the
  Homebrew libraries it loads and MoltenVK with its driver manifest) and
  `Build_Windows_Installer` (an Inno Setup script compiled with the version and
  paths as defines). The text parts -- `Nfpm_Configuration`,
  `Info_Property_List`, `With_Library_Path`, `Shared_Library_Dependencies`,
  `Needed_Libraries`, `Leading_Version`, `Windows_File_Version` and
  `Manifest_Value` -- are public and tested. The application's names, texts
  and extra files stay in the caller: launcher's and files' shell scripts
  became a small `package_installers` program each.

- **`Project_Tools.Ada_Source.Tokens`**: one Ada lexer for checks that must not
  be fooled by a comment or a literal. `Tokens_Of` gives the words, literals
  and delimiters with their lines; `Without_Comments` gives the source with its
  comments gone (optionally its strings blanked), laid out as before. Both run
  on one scanner, so they agree on where a comment, a string and a character
  literal start -- a tick after a name or `)` is an attribute's
  (`String'("x")`), not a character literal. `Past_Name_Prefix`,
  `Past_Parentheses`, `Past_Qualifier` and `Past_Openers` walk the tokens.
  files' check_all had this lexer and a second, simpler comment stripper; both
  now use this one.

### Fixed

- A file another task of the program has open is read and written all the same: GNAT's default
  open form refuses a file the program already has open (`Use_Error: reopening shared file`);
  every Open and Create of a file now says `shared=no`.

- **`Require_Registered_Test_Packages` accepts subunit test bodies.** It asked
  every test body for a spec, so a large test package could not keep its test
  bodies in their own files (`is separate`); a subunit is now skipped.

### Changed

- **`Project_Tools.TOML` reads a key whether or not the caller included its
  `=`.** The readers took the text after the key and required a value there, so
  a caller passing `"version"` rather than `"version = "` met the `=` where a
  value should be, got `Malformed`, and — through `String_Value_After` and its
  neighbours — `""` or zero. Two empty strings compare equal, which is how a
  check in Adash compared the version recorded in two files, read nothing out
  of either, and passed for years, including on runs made to prove it worked.

  `version`, `version =` and `version = ` now find the same value. Every caller
  in the workspace already passed the `=`, so nothing downstream changes shape;
  what changes is that the mistake no longer answers silently.

- **The first occurrence that parses is the answer.** The first match used to
  win even when it did not parse, and the first match is very often the word
  written in the comment above its own entry. Each parser walks occurrences
  until one yields a value, and reports `Malformed` only when none does.

### Added

- Coverage summaries, token-aware source scanning and fixture seeding.
- Managed process capture helpers, and a helper for a process's command output.
- Reusable workflow helper APIs, and a single-file copy helper.
- `Stale_Doc_Scaffolding`, a release check for documentation nobody finished.
- `Files.Any_File_Contains`, for source assertions that do not name a path.

### Fixed

- A line's value no longer carries a trailing carriage return, which made a
  value read on Windows differ from the same value read anywhere else.
- Bytes are printed as they were read.
- The build fails on warnings and style, rather than reporting them.

## Releasing

There is no release procedure here yet. The first thing one has to settle is
what a version means for a crate whose consumers all pin it by path: until they
stop, a tag here is a label on a commit rather than something Alire resolves.
