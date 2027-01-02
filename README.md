# codestats (cs)

[![Crates.io](https://img.shields.io/crates/v/codestats.svg)](https://crates.io/crates/codestats)
[![License](https://img.shields.io/crates/l/codestats.svg)](LICENSE)
[![MSRV](https://img.shields.io/badge/MSRV-1.88+-blue)](#)

The fastest and most accurate code counter around. Think that's wrong? Open an issue with [numbers](#benchmarks) or [a miscounted file](#accuracy) and I'll change this line.

codestats counts the code, comment, blank, and shebang lines in a codebase by language, and reports them as text, JSON, CSV, TSV, Markdown, or HTML. Use it for audits, comparisons, scripts, or to see how much code is in a directory.

## Features

- Counts files, lines, and bytes by language.
- Counts code embedded in other files by that code's own language rules, including:
  - Scripts and styles in HTML, Vue, Svelte, Astro, and HTML templates.
  - The HTML around `<?php ... ?>` blocks in PHP files.
  - Code blocks in Markdown, AsciiDoc, Org, and reStructuredText.
  - The code in literate Haskell, Agda, and Idris programs, whose prose counts as comments.
  - The code cells in Jupyter notebooks, in the notebook's kernel language or the language a cell magic such as `%%bash` names. Markdown cells count as comments, and outputs aren't counted.
- Respects `.gitignore` and `.ignore` files, and matches them whatever the case where git does, as on Windows.
- Skips generated files, such as lockfiles, minified scripts and styles, translations, IDE project files, and files marked `DO NOT EDIT`.
- Skips vendored code, such as Go's `vendor` directory and `third_party`, as GitHub does.
- Reads the linguist attributes in `.gitattributes` files, the same way GitHub does.
- Filters by language, glob pattern, and directory depth.
- Shows counts per file or per directory.
- Recognizes more than 770 languages.
- Handles UTF-8, UTF-16, and legacy text encodings.

## Install

### Download a binary

Download the binary for your platform from [GitHub Releases](https://github.com/trypsynth/codestats/releases/latest):

| Platform | Download |
| --- | --- |
| Linux x86_64 | [cs-x86_64-unknown-linux-gnu](https://github.com/trypsynth/codestats/releases/latest/download/cs-x86_64-unknown-linux-gnu) |
| Linux ARM64 | [cs-aarch64-unknown-linux-gnu](https://github.com/trypsynth/codestats/releases/latest/download/cs-aarch64-unknown-linux-gnu) |
| Linux x86_64, static (musl) | [cs-x86_64-unknown-linux-musl](https://github.com/trypsynth/codestats/releases/latest/download/cs-x86_64-unknown-linux-musl) |
| Linux ARM64, static (musl) | [cs-aarch64-unknown-linux-musl](https://github.com/trypsynth/codestats/releases/latest/download/cs-aarch64-unknown-linux-musl) |
| macOS Intel | [cs-x86_64-apple-darwin](https://github.com/trypsynth/codestats/releases/latest/download/cs-x86_64-apple-darwin) |
| macOS Apple Silicon | [cs-aarch64-apple-darwin](https://github.com/trypsynth/codestats/releases/latest/download/cs-aarch64-apple-darwin) |
| Windows x86_64 | [cs-x86_64-pc-windows-gnu.exe](https://github.com/trypsynth/codestats/releases/latest/download/cs-x86_64-pc-windows-gnu.exe) |
| Windows ARM64 | [cs-aarch64-pc-windows-gnullvm.exe](https://github.com/trypsynth/codestats/releases/latest/download/cs-aarch64-pc-windows-gnullvm.exe) |

The standard Linux binaries need glibc 2.17 or later and run faster than the static ones. Use the static binaries on systems without glibc, such as Alpine.

On Linux and macOS, make the binary executable and move it to a directory on your `PATH`:

```bash
chmod +x cs-*
sudo mv cs-* /usr/local/bin/cs
```

### Install with Cargo

```bash
cargo install codestats
```

This requires Rust 1.88 or later. Release binaries are built with profile-guided optimization, so they run faster than a build from `cargo install`. The minimum Rust version only increases in minor releases, never in patch releases.

### Build from source

```bash
git clone https://github.com/trypsynth/codestats
cd codestats
cargo install --path .
```

## Quick start

Count the current directory:

```bash
cs
```

Count several paths together:

```bash
cs src tests build.rs
```

Files are listed by the path you gave, such as `src/main.rs`. If you give the same path twice, or a path inside another one you gave, its files are counted once.

Count a list of files from standard input:

```bash
git ls-files -z | cs -
fd -e rs | cs -
```

The list can have one path per line or NUL-separated paths, in UTF-8, or in UTF-16 with a byte order mark, as Windows PowerShell writes it. Directories in the list are walked. The usual filters apply, except `.gitignore`, so hidden files are skipped unless you pass `-H`. A symbolic link to a file counts as that file. A symbolic link to a directory is followed only with `--symlinks`.

Show per-file counts for `src/` as JSON:

```bash
cs -v src -o json
```

Compare with an earlier release:

```bash
cs diff v1.0.0               # v1.0.0 against the working tree
cs diff v1.0.0 --to v2.0.0   # two revisions
```

For each language, `cs diff` shows the files, lines, code, comments, and blanks in both versions, and the change. Both sides count the files git tracks, with the same filters, so only real changes appear.

More examples:

```bash
cs -t 10                                         # only the 10 largest languages
cs -L rust                                       # only Rust
cs -e 'test_*' -e '*.md'                         # exclude glob patterns
cs --exclude-lang markdown --exclude-lang toml   # exclude languages
cs --symlinks -H                                 # follow symbolic links, include hidden files
cs --no-gitignore                                # include files .gitignore excludes
cs -D                                            # counts by directory
cs langs                                         # list supported languages
cs completions bash                              # shell completions
```

## Output formats

- `human` (default) for terminals.
- `json` or `json-compact` for scripts.
- `csv` or `tsv` for spreadsheets.
- `markdown` or `html` for documents and dashboards.

### JSON

Every level of a JSON report counts lines the same way. `paths` lists the paths that were counted. `files` appears with `--verbose`, and `directories` with `--by-dir`. `cs diff -o json` reports its `from` and `to` counts in the same shape.

A language or file that contains code in another language, such as Rust in a Markdown file, has an `embedded` list with each embedded language and its lines. Those lines are also included in the language's or file's own `lines`.

```json
"embedded": [{ "name": "Rust", "lines": { "total": 120, "code": 96, "comment": 14, "blank": 10, "shebang": 0 } }]
```

```json
{
	"schema_version": 2,
	"paths": ["src"],
	"totals": {
		"file_count": 30,
		"lines": { "total": 5956, "code": 5083, "comment": 331, "blank": 542, "shebang": 0 },
		"bytes": 195221
	},
	"languages": [
		{
			"name": "Rust",
			"file_count": 30,
			"lines": { "total": 5956, "code": 5083, "comment": 331, "blank": 542, "shebang": 0 },
			"bytes": 195221,
			"files": [{ "path": "cli.rs", "lines": { "total": 328, "code": 264, "comment": 39, "blank": 25, "shebang": 0 }, "bytes": 12873 }]
		}
	],
	"hidden_languages": 0
}
```

### Stability

Starting with 1.0, JSON fields, CSV and TSV columns, and configuration file keys only change in a new major version.

`schema_version` increases whenever a JSON field is renamed, removed, or changes meaning. New fields can appear without a version change, so your scripts should ignore fields they don't recognize.

## Command-line options

Usage: `cs [OPTIONS] [PATH]...`

If you don't give a path, codestats counts the current directory. If the path is `-`, it reads the paths to count from standard input.

- `-q, --quiet`: show only the totals.
- `-v, --verbose`: also show the counts for each file.
- `--no-gitignore`: ignore `.gitignore` files.
- `--no-gitattributes`: ignore the linguist attributes in `.gitattributes` files. See [Linguist attributes](#linguist-attributes).
- `--include-generated`: count generated files. See [Generated files](#generated-files).
- `--include-vendored`: count vendored code. See [Vendored code](#vendored-code).
- `--show-skipped`: instead of the counts, report the files that codestats leaves out as generated, vendored, or documentation, and how many lines each reason leaves out. With `-v`, it lists every file. It writes text or JSON. See [Skipped files](#skipped-files).
- `--git`: count only the files that git tracks, including in submodules. `.gitignore` doesn't apply to tracked files.
- `--max-depth <N>`: descend at most N directory levels.
- `--min-lines <N>`: hide languages with fewer than N lines.
- `-H, --hidden`: include hidden files and directories. The `.git` directory is always skipped.
- `--symlinks`: follow symbolic links. A link to one of its own parent directories is skipped and reported as an error.
- `-e, --exclude <PATTERN>`: exclude files and directories that match a glob pattern. Repeatable. On Windows, the pattern can use `\` or `/` between directories.
- `-L, --lang <LANGUAGE>`: count only this language. Repeatable, or comma-separated. Can't be combined with `--exclude-lang`.
- `--exclude-lang <LANGUAGE>`: don't count this language. Repeatable, or comma-separated. Can't be combined with `--lang`.
- `--ext <EXT>`: count only files with this extension, such as `rs` or `py`. Repeatable, or comma-separated.
- `-n, --number-style <plain|comma|underscore|space>`: how to format numbers. Default: `plain`.
- `-u, --size-units <binary|decimal>`: the units for sizes. Default: `binary`.
- `-p, --precision <0-6>`: decimal places in percentages. Default: `1`.
- `-s, --sort-by <lines|code|comments|blanks|files|size|name>`: how to sort languages and files. Default: `lines`.
- `-d, --sort-direction <asc|desc>`: the sort direction. Default: `desc`.
- `-t, --top-languages <N>`: show only the N largest languages. N must be at least 1; to show only the totals, use `--quiet`.
- `-D, --by-dir`: show counts by directory instead of by language.
- `-o, --output <human|json|json-compact|csv|tsv|markdown|html>`: the output format. Default: `human`.
- `--indent <tab|1-8>`: the indentation of human-readable output, as a tab or a number of spaces. Default: `tab`.
- `--fail-on-error`: exit with an error if any file couldn't be read.
- `-c, --config <PATH>`: use this configuration file.
- `--no-config`: don't read any configuration file.
- `-h, --help`: show help.
- `-V, --version`: show the version.

### Exit status

- `0`: success.
- `1`: an error, including a file that couldn't be read when you pass `--fail-on-error`.
- `2`: invalid arguments.

## Subcommands

- `diff <FROM> [PATH]`: compare counts by language between a git revision and the working tree, or another revision with `--to <REV>`.
- `langs`: list the supported languages.
- `completions <shell>`: generate shell completions, for example for `bash`, `zsh`, or `fish`.
- `init`: write a configuration file that lists every setting.

## Configuration

codestats can read settings from a TOML file. Options on the command line override the file. An unknown key in the file is an error, so typos don't go unnoticed.

codestats uses the first of these files that exists:

1. The file you pass with `--config <path>`. It's an error if this file doesn't exist.
2. `./.codestats.toml`
3. `./codestats.toml`
4. `codestats/config.toml` in your configuration directory: `$XDG_CONFIG_HOME` or `~/.config` on Linux, `~/Library/Application Support` on macOS, and `%APPDATA%` on Windows
5. `~/.codestats.toml`

To ignore all of these files, for example in a benchmark or a script that has to behave the same on every machine, pass `--no-config`.

### Example configuration

```toml
paths = ["src", "tests"]  # Relative to this file.

[analysis]
verbosity = "verbose"
respect_gitignore = true
respect_gitattributes = true  # Use the linguist attributes in .gitattributes files.
git_tracked_only = false  # true counts only the files git tracks.
include_hidden = true
follow_symlinks = false
include_generated = false
include_vendored = false
max_depth = 5
exclude_patterns = ["languages.json5", "*.tmp", "node_modules/*"]  # File names or glob patterns.
include_languages = ["rust", "python"]  # Count only these languages.
# exclude_languages = ["markdown", "toml"]  # Or skip these. You can't set both.
include_extensions = ["rs", "py"]  # Count only these extensions.
fail_on_error = false

[display]
number_style = "comma"
size_units = "decimal"
precision = 4
sort_by = "files"
sort_direction = "desc"
output = "human"
top_languages = 10
min_lines = 100
by_dir = false
indent = "tab"
```

## Generated files

By default, codestats skips generated files. To count them, pass `--include-generated`.

A file counts as generated in any of these cases:

- **Its linguist attribute says so.** See [Linguist attributes](#linguist-attributes).
- **Its name says so.** These files count as generated by their names:
  - Lockfiles, such as `Cargo.lock` and `package-lock.json`.
  - Minified files, such as `*.min.js` and `*.min.css`.
  - Translations, which tools extract and merge: Gettext (`*.po`, `*.pot`), XLIFF (`*.xliff`, `*.xlf`), .NET resources (`*.resx`), and Group Policy language files (`*.adml`).
  - Files that IDEs and interface designers save: Visual Studio solutions (`*.sln`) and filters (`*.vcxproj.filters`), per-user project settings (`*.csproj.user`), Visual C++ 2008 projects (`*.vcproj`), ReSharper settings (`*.DotSettings`), IntelliJ modules (`*.iml`), Eclipse projects (`.project`, `.classpath`, `.cproject`), Interface Builder files (`*.xib`, `*.storyboard`), and Qt Designer and Glade files (`*.ui`, `*.glade`).
- **It's a project file Visual Studio wrote.** A `.vcxproj` file, or a `.csproj`, `.vbproj`, or `.fsproj` file from before SDK-style projects, has the `http://schemas.microsoft.com/developer/msbuild/2003` namespace. An SDK-style project, such as `<Project Sdk="Microsoft.NET.Sdk">`, is written by hand and counts as MSBuild.
- **Its header says so.** codestats reads the comments at the start of each file, up to the first line of code, and looks for a note that a tool wrote the file. For example:
  - `// Code generated by stringer; DO NOT EDIT.` (Go)
  - `// Generated by the protocol buffer compiler.  DO NOT EDIT!` (protobuf)
  - `// <auto-generated />` (C#)
  - `// @generated by pegen`, or any other `@generated`
  - `/* automatically generated by rust-bindgen */`
  - `# This makefile was generated by bakefile.` followed closely by `# Do not modify`

A comment that only mentions generated code, such as `// Retrieves the auto-generated key`, doesn't make a file generated.

## Vendored code

By default, codestats skips vendored code: code that a project copies in from other projects. GitHub leaves it out of its language statistics too. To count it, pass `--include-vendored`.

A file counts as vendored in any of these cases:

- **Its linguist attribute says so.** See [Linguist attributes](#linguist-attributes).
- **It's in a directory named for vendored code.** These are `third_party` and `3rdparty`, in any of their spellings, such as `third-party` or `ThirdParty`, and `node_modules`, `bower_components`, `Pods`, and `Carthage`.
- **It's in a `vendor` directory beside a manifest that fills it.** The manifests are `go.mod`, `composer.json`, `Gemfile`, and `Cargo.toml`. Other `vendor` directories, such as `arch/riscv/include/asm/vendor` in Linux, usually hold the project's own code, so they're counted.

A directory you name on the command line is counted even if it's vendored, so `cs vendor` counts what's in `vendor`. Files listed on standard input are counted wherever they are. To count the files in one vendored directory, mark them `-linguist-vendored`.

## Skipped files

To see what codestats leaves out, and why, pass `--show-skipped`. It reports the files skipped for each reason, with the lines they hold and the flags that would count them. For example, in kubernetes:

```
$ cs --show-skipped
Skipped 8931 files with 3020062 lines.

Generated, by name: 13 files, 29760 lines. Pass --include-generated to count them.

Generated, by header: 2598 files, 328015 lines. Pass --include-generated to count them.

Generated, marked linguist-generated: 1449 files, 1104503 lines. Pass --include-generated or --no-gitattributes to count them.

Vendored, in a vendored directory: 4871 files, 1557784 lines. Pass --include-vendored to count them, and --include-generated too for 434 of them, which are also generated.
```

Pass `-v` to list each file, with its language and lines, and `-o json` for JSON. A file left out for several reasons is listed once. A vendored file is listed as vendored, and the report says how many vendored files are also generated. Files that codestats doesn't count for other reasons, such as images, binaries, files in languages it doesn't know, and ignored files, aren't listed.

## Linguist attributes

GitHub uses the linguist attributes in `.gitattributes` files for its language statistics, and codestats uses them the same way:

| Attribute | Effect |
| --- | --- |
| `linguist-generated` | The file is generated, so it's skipped unless you pass `--include-generated`. |
| `-linguist-generated` or `linguist-generated=false` | The file isn't generated, even if its name or header looks like it is. |
| `linguist-vendored` | The file is vendored, so it's skipped unless you pass `--include-vendored`. |
| `-linguist-vendored` or `linguist-vendored=false` | The file isn't vendored, even if its directory looks like it is. |
| `linguist-documentation` | The file is skipped. |
| `linguist-language=Name` | The file is counted as `Name`, with the exceptions below. |

codestats ignores `linguist-language` when:

- It doesn't recognize `Name`.
- The file's name already identifies exactly one language. For example, `*.bgt` files stay BGT and `*.nvgt` files stay NVGT, even though many projects map them to AngelScript because GitHub doesn't recognize BGT or NVGT.

When the file's name matches no language or several, such as `*.h` or `*.pp`, `Name` decides.

For example:

```gitattributes
**/zz_generated.*.go linguist-generated
lib/libc/**          linguist-vendored
*.fixed              linguist-language=Rust
```

codestats reads the `.gitattributes` files in the directories it counts, and in the directories above them up to the repository root. A file in a deeper directory overrides one higher up, and within a file, later lines override earlier ones. Macros, such as `[attr]generated linguist-generated`, are expanded.

With `--git` and `cs diff`, the working tree's `.gitattributes` files apply to every revision, so both sides of a comparison follow the same rules.

To ignore linguist attributes, pass `--no-gitattributes`.

## Technical notes

### Memory-mapped files

codestats memory-maps files of 256 KB or larger, which makes reading them faster. Don't modify files while codestats is counting them.

### Threads

codestats counts files on several threads, each keeping its own totals, and combines them at the end. You can run several codestats processes on different directories at once, but don't run more than one on the same directory.

## Accuracy

Every change is checked in CI against [LineJudge](https://github.com/loc-conformance/linejudge), a collection of tricky files: comment markers in strings, raw strings, heredocs, languages embedded in other languages, and more. LineJudge checks codestats against the counting rules declared in [`.linejudge`](.linejudge).

Each tool is judged against its own declared rules, so a failure means that the tool breaks its own rules. Results with LineJudge 0.4.0, using each tool's default rules:

| Tool | Cases that agree, out of 107 |
| --- | ---: |
| mezura 3.5.0 | **107** |
| codestats 1.2.0 | 106 |
| scc 4.1.0 | 77 |
| cloc 2.10 | 53 |
| tokei 15.0.0 | 50 |

The case codestats misses has a triple-quoted string passed as an argument, which codestats 1.2.0 counts as code rather than as documentation. LineJudge 0.4.0 can't express that rule yet. Support for it is merged, and will be in LineJudge's next release.

codestats' answers are recorded in [`.linejudge/recorded/codestats.toml`](.linejudge/recorded/codestats.toml), and CI fails if any of them changes, apart from that case's.

To run LineJudge locally:

1. Install LineJudge.
2. Run `cargo build --release`.
3. Run `linejudge check --counter codestats`.

## Benchmarks

All times are for files already in the file cache, on an AMD Ryzen 9 5950X (16 cores, 32 threads) with 128 GB of RAM. The Linux times are from Debian 13 under WSL 2, with the repositories on its own disk, so they may differ from Linux running on the hardware itself. They use the x86-64 Linux glibc binary that CI built at commit `7c7f4e9`, which is built the same way as a release.

### Equal work

In these tables, every tool counts the same files. [linebench](https://github.com/loc-conformance/linebench) pins each repository's commit, turns off each tool's filters, and checks that each tool's file and line counts are within 1% of the repository's.

Median time:

| Repository | Files | Lines | codestats | mezura | scc | tokei |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| [cpython](https://github.com/python/cpython) | 3,554 | 2.2M | **12 ms** | 19 ms | 32 ms | 72 ms |
| [jdk](https://github.com/openjdk/jdk) | 61,420 | 13M | **60 ms** | 75 ms | 186 ms | 721 ms |
| [linux](https://github.com/torvalds/linux) | 63,738 | 36M | **90 ms** | 112 ms | 306 ms | 804 ms |

Median peak memory:

| Repository | codestats | mezura | scc | tokei |
| --- | ---: | ---: | ---: | ---: |
| [cpython](https://github.com/python/cpython) | **14 MB** | 15 MB | 53 MB | 18 MB |
| [jdk](https://github.com/openjdk/jdk) | **21 MB** | 37 MB | 112 MB | 57 MB |
| [linux](https://github.com/torvalds/linux) | **120 MB** | 194 MB | 424 MB | 224 MB |

To reproduce these tables, run the following command with linebench 0.4.1, after running `linebench fetch --counters all --corpus all`:

```sh
linebench run cpython,linux,jdk --counters scc,tokei,mezura,codestats@dev --given codestats@dev=path/to/cs --definition codestats@dev=.linebench/codestats.toml --add .linebench
```

Each tool ran 30 times, half of them in reverse order. These tables measure codestats, mezura 3.5.0, scc 4.1.0, and tokei 15.0.0, the versions linebench 0.4.1 fetches.

### Default settings

In these tables, every tool runs with no flags, which is how most people use it. The tools don't count the same files, so compare these times with care. For example, mezura counts 40,234 files in rust, where codestats counts 45,414. The file and line counts in the table are from codestats.

Median time:

| Repository | Files | Lines | codestats | mezura | tokei | scc | gocloc |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| [ripgrep](https://github.com/BurntSushi/ripgrep) | 156 | 65K | **3.8 ms** | 13 ms | 13 ms | 13 ms | 45 ms |
| [cli](https://github.com/cli/cli) | 1,102 | 312K | **6.4 ms** | 14 ms | 23 ms | 18 ms | 114 ms |
| [nvda](https://github.com/nvaccess/nvda) | 1,088 | 298K | **6.7 ms** | 14 ms | 34 ms | 20 ms | 136 ms |
| [wxWidgets](https://github.com/wxWidgets/wxWidgets) | 4,138 | 1.6M | **18 ms** | 27 ms | 124 ms | 54 ms | 433 ms |
| [cpython](https://github.com/python/cpython) | 4,822 | 2.5M | **17 ms** | 24 ms | 84 ms | 45 ms | 617 ms |
| [kubernetes](https://github.com/kubernetes/kubernetes) | 18,244 | 4.3M | **35 ms** | 40 ms | 268 ms | 120 ms | 1.88 s |
| [rust](https://github.com/rust-lang/rust) | 45,414 | 5.2M | **62 ms** | 73 ms | 382 ms | 136 ms | 2.27 s |
| [linux](https://github.com/torvalds/linux) | 92,982 | 44M | **123 ms** | 146 ms | 873 ms | 451 ms | 9.45 s |

Median peak memory:

| Repository | codestats | mezura | tokei | scc | gocloc |
| --- | ---: | ---: | ---: | ---: | ---: |
| [ripgrep](https://github.com/BurntSushi/ripgrep) | **6.5 MB** | 7.1 MB | 7.0 MB | 27 MB | 31 MB |
| [cli](https://github.com/cli/cli) | 6.7 MB | 8.2 MB | **6.6 MB** | 34 MB | 37 MB |
| [nvda](https://github.com/nvaccess/nvda) | 8.3 MB | **8.1 MB** | 36 MB | 39 MB | 38 MB |
| [wxWidgets](https://github.com/wxWidgets/wxWidgets) | 25 MB | **22 MB** | 128 MB | 78 MB | 40 MB |
| [cpython](https://github.com/python/cpython) | 19 MB | **19 MB** | 25 MB | 74 MB | 44 MB |
| [kubernetes](https://github.com/kubernetes/kubernetes) | 26 MB | **25 MB** | 58 MB | 111 MB | 52 MB |
| [rust](https://github.com/rust-lang/rust) | **39 MB** | 52 MB | 95 MB | 150 MB | 65 MB |
| [linux](https://github.com/torvalds/linux) | 128 MB | 294 MB | 290 MB | 465 MB | **110 MB** |

Each tool ran 20 times, or 10 times for rust and linux, in rounds of two runs per tool. The tools' order flips each round, with a pause between rounds, so a processor that slows down as it heats up doesn't favor one tool.

To reproduce these tables, run `CS=path/to/cs scripts/bench.sh`, which pins each repository's commit. It uses hyperfine 2.0.0 and these tools: mezura 3.5.0, tokei 15.0.0, scc 4.1.0, and gocloc 0.7.0.

### Windows

These times are from the same computer, on Windows 11 itself, with Microsoft Defender real-time protection on. They use the x86-64 Windows binary that CI built at commit `7c7f4e9`, compared with mezura 3.5.0, scc 4.1.0, and tokei 15.0.0, which has no Windows download and was built with cargo. Each time is a median of 10 to 40 runs for files already in the file cache, and includes about 15 ms to start a process.

| Repository | Files | Lines | Settings | codestats | mezura | scc | tokei |
| --- | ---: | ---: | --- | ---: | ---: | ---: | ---: |
| [cpython](https://github.com/python/cpython) | 3,626 | 2.3M | Equal work | **47 ms** | 58 ms | 90 ms | 105 ms |
| [kubernetes](https://github.com/kubernetes/kubernetes) | 18,399 | 5.6M | Equal work | **170 ms** | 183 ms | 285 ms | 394 ms |
| [ripgrep](https://github.com/BurntSushi/ripgrep) | 156 | 65K | Default | **22 ms** | 34 ms | 43 ms | 35 ms |
| [cli](https://github.com/cli/cli) | 1,102 | 312K | Default | **33 ms** | 41 ms | 59 ms | 66 ms |
| [cpython](https://github.com/python/cpython) | 4,822 | 2.5M | Default | **65 ms** | 66 ms | 115 ms | 145 ms |
| [kubernetes](https://github.com/kubernetes/kubernetes) | 18,244 | 4.3M | Default | **215 ms** | 235 ms | 392 ms | 701 ms |

For equal work, the tools' file and line counts are within 1% of each other, except that tokei counts 67 more files in cpython, which are short scripts without an extension, for the most part. At default settings, the tools don't count the same files. For example, in cpython, mezura counts 3,685 files, where codestats counts 4,822. The file and line counts in the table are from codestats.

To reproduce this table, run `powershell -ExecutionPolicy Bypass -File scripts/bench-windows.ps1`, which prints it.

## License

codestats is licensed under the [MIT License](LICENSE).
