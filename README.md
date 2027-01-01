# Developer Workstation Framework

## 📌 At A Glance

An engineering-first framework for building, maintaining and validating a reproducible macOS development workstation with Bash.

<p align="left">
  <a href="https://www.apple.com/macos/"><img alt="Platform: macOS" src="https://img.shields.io/badge/platform-macOS-black?logo=apple&style=flat-square" /></a>
  <a href="https://www.gnu.org/software/bash/"><img alt="Shell: Bash" src="https://img.shields.io/badge/shell-Bash-4EAA25?logo=gnu-bash&style=flat-square" /></a>
  <a href="https://github.com/SunnyJayaRaju/workstation-framework/actions/workflows/quality.yml"><img alt="CI: Shell Quality" src="https://img.shields.io/github/actions/workflow/status/SunnyJayaRaju/workstation-framework/quality.yml?branch=main&label=CI&style=flat-square" /></a>
  <a href="https://www.shellcheck.net/"><img alt="ShellCheck: enabled" src="https://img.shields.io/badge/ShellCheck-enabled-4EAA25?logo=shellcheck&logoColor=white&style=flat-square" /></a>
  <a href="https://github.com/bats-core/bats-core"><img alt="Bats: enabled" src="https://img.shields.io/badge/Bats-enabled-4EAA25?logo=bats&logoColor=white&style=flat-square" /></a>
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/github/license/SunnyJayaRaju/workstation-framework?style=flat-square" /></a>
  <a href="https://github.com/SunnyJayaRaju/workstation-framework/releases"><img alt="Version: v2.5.0" src="https://img.shields.io/badge/version-v2.5.0-blue?style=flat-square" /></a>
</p>

The full setup steps are in [Installation](#-installation).

## 🗂️ Table of Contents

- [At A Glance](#-at-a-glance)
- [Overview](#-overview)
- [Why This Project?](#-why-this-project)
- [Design Philosophy](#-design-philosophy)
- [Key Features](#-key-features)
- [Technology Stack](#-technology-stack)
- [Current Release](#-current-release)
- [Repository Structure](#-repository-structure)
- [Prerequisites](#-prerequisites)
- [Installation](#-installation)
- [Configuration](#%EF%B8%8F-configuration)
- [Available Utilities](#-available-utilities)
- [Ruby and Homebrew: Three Rules](#-ruby-and-homebrew-three-rules)
- [Development Workflow](#-development-workflow)
- [Development Commands](#%EF%B8%8F-development-commands)
- [Automated Testing](#-automated-testing)
- [Continuous Integration](#-continuous-integration)
- [Documentation](#-documentation)
- [Roadmap](#%EF%B8%8F-roadmap)
- [Contributing](#-contributing)
- [License](#-license)
- [Acknowledgements](#-acknowledgements)

## 🧭 Overview

Developer Workstation Framework is a structured, engineering-focused toolkit for building and maintaining
a reproducible macOS development environment.

Rather than collecting standalone shell scripts over time, this project treats workstation management as a
software engineering discipline. Every utility follows common coding standards, centralized configuration,
reusable libraries, automated validation, behavioral testing and continuous integration.

The result is a framework that is easier to understand, extend, maintain, and confidently evolve over time.

## ❓ Why This Project?

Most workstation setup repositories eventually become difficult to maintain because they evolve organically:

- Scripts become duplicated.
- Configuration is scattered.
- Documentation falls behind implementation.
- Validation becomes manual.
- Small changes introduce regressions.

Developer Workstation Framework addresses these problems by organizing workstation automation into a maintainable
engineering project with clearly separated responsibilities.

Instead of treating infrastructure as a collection of scripts, the repository treats it as real software.

## 🧱 Design Philosophy

The framework is guided by several engineering principles.

### Reusability

Common functionality belongs in shared libraries instead of being duplicated across utilities.

### Simplicity

Each script should perform one responsibility well.

### Maintainability

Readable code is preferred over clever code.

### Automation

Quality verification should be automated whenever possible.

### Consistency

Every utility follows the same project structure, coding standards, logging style, and validation process.

### Reliability

Configuration, testing, and validation should produce deterministic results both locally and in continuous integration environments.

## ✨ Key Features

### Modular Bash Architecture

Shared libraries eliminate duplicated logic and provide reusable functionality for:

- Logging
- Configuration loading
- Filesystem operations
- Validation helpers
- Backup path and manifest handling
- ANSI color output (owned by the logging library)

### Centralized Configuration

Configuration is managed through dedicated configuration files with predictable precedence.

Priority order:

1. Environment variables
2. `config/user.conf`
3. `config/default.conf`

This allows local customization without modifying repository defaults while remaining friendly to CI pipelines.

### Built-in Utilities

The framework includes utilities for:

- Installing framework utilities
- Updating installations
- Removing installations
- Repository synchronization
- Configuration backup
- Configuration restore
- Repository verification
- Framework diagnostics
- Cleanup
- Shell quality validation

#### Where the Utilities Are Installed

`install.sh` writes every utility to `INSTALL_DIR`, which defaults to
`~/.local/bin`. That directory must be on your `PATH` for the utilities to be
runnable by name; `doctor.sh` reports what it finds, and `update.sh`
reinstalls in place. See `config/default.conf` for `INSTALL_DIR`.

### Quality Assurance

Every change is verified using:

- Bash syntax validation
- ShellCheck static analysis
- shfmt formatting verification
- Automated Bats behavioral tests
- GitHub Actions Continuous Integration

#### Reproducing CI Locally

- `make ci-local` prints your `bash`, `bats`, `shellcheck` and `shfmt` versions, warns when they differ from CI's pins, then runs CI's steps in order: `syntax`, `shellcheck -x`, `shfmt -d -i 4 -ci`, `bats tests`, `make check`, `make doctor`.
- `make test-bash32` runs the whole suite under `/bin/bash`, which is bash 3.2 on macOS; it skips with a message on systems without `/bin/bash`.
- The zsh guard lives at `templates/guard.zsh`; `install.sh` does not touch your shell files. To activate it: `cp templates/guard.zsh ~/.config/zsh/guard.zsh`, then `echo 'source ~/.config/zsh/guard.zsh' >> ~/.zshrc`.
- `make verify-machine` is **not** part of CI: it compares the guard installed at `~/.config/zsh/guard.zsh` against `templates/guard.zsh` and checks that topgrade really has both gem steps disabled, reporting MATCH or DIFFERENT.
- `make verify-protection` is also local and read-only: it asks GitHub what `main`'s branch protection requires and compares it with `.github/required-checks.txt`, because those two drifting apart makes a green PR unmergeable.
- It is read-only and repairs nothing; run it when you want to know whether this machine still matches the repository.
- The first two mirror `.github/workflows/quality.yml`; if CI is red, run them before pushing.

### Documentation-Driven Development

Documentation is treated as part of the codebase.

The repository includes:

- Architecture documentation
- Coding standards
- Security policy (SECURITY.md)
- Commit conventions (docs/COMMIT_CONVENTION.md)
- Review checklist
- Changelog

### Engineering Workflow

Development follows a consistent lifecycle:

<details>
<summary><b>Click to Open the Diagram</b></summary>

```mermaid
%%{init: {'flowchart': {'nodeSpacing': 40, 'rankSpacing': 50, 'padding': 16}}}%%
flowchart LR
  A["📐 Design"] --> B["⚒️ Implement"] --> C["✅ Validate"] --> D["🧪 Test"] --> E["🔍 Review"] --> F["📤 Release"]
```

</details>

## 🔧 Technology Stack

| Category           | Technology         |
| ------------------ | ------------------ |
| Operating System   | macOS              |
| Shell              | Bash               |
| Version Control    | Git                |
| Repository Hosting | GitHub             |
| CI/CD              | GitHub Actions     |
| Testing            | Bats               |
| Static Analysis    | ShellCheck         |
| Formatting         | shfmt              |
| Editor             | Visual Studio Code |
| Documentation      | Markdown           |

## 🚀 Current Release

**Version:** **v2.5.0**

### Highlights

- Modular Bash architecture
- Shared utility libraries
- Centralized configuration management
- Automated behavioral testing
- Continuous Integration
- Engineering documentation
- Reusable workstation utilities
- Consistent project structure

## 📁 Repository Structure

```text
workstation-framework/
├── .editorconfig           # Shared editor settings
├── .github/                # GitHub workflows, templates, CODEOWNERS
├── .gitignore              # Files ignored by Git
├── .shellcheckrc           # ShellCheck configuration
├── .vscode/                # Recommended VS Code configuration
├── assets/                 # Project assets
├── CODE_OF_CONDUCT.md      # Community conduct policy
├── config/                 # Framework configuration
├── CONTRIBUTING.md         # Contribution guide
│   ├── default.conf
│   ├── example.conf
│   └── user.conf
├── docs/                   # Project documentation
├── scripts/
│   ├── lib/                # Shared Bash libraries
│   ├── backup.sh
│   ├── check-project.sh
│   ├── repo-clean.sh
│   ├── doctor.sh
│   ├── install.sh
│   ├── mac-routine.sh
│   ├── restore.sh
│   ├── shell-quality.sh
│   ├── sync.sh
│   ├── uninstall.sh
│   └── update.sh
├── SECURITY.md             # Security policy
├── templates/              # Script templates
├── tests/                  # Automated Bats tests
├── LICENSE
├── Makefile
├── README.md
└── VERSION
```

The repository is intentionally organized to separate framework logic, reusable libraries, configuration, documentation, testing, and project assets.

## ✅ Prerequisites

Developer Workstation Framework currently targets macOS.

Required tools:

- Bash
- Git
- ShellCheck
- shfmt
- jq (required by the 1Password backend in `scripts/lib/secrets.sh`)
- Bats (for development and testing)

Recommended:

- Visual Studio Code
- Homebrew

## 💾 Installation

Clone the repository:

```bash
git clone https://github.com/SunnyJayaRaju/workstation-framework.git

cd workstation-framework
```

Install the framework:

```bash
./scripts/install.sh
```

Verify the installation:

```bash
./scripts/doctor.sh
```

## ⚙️ Configuration

Framework configuration is stored in the `config/` directory.

```text
config/
├── default.conf
├── example.conf
└── user.conf
```

Configuration precedence follows standard Unix conventions:

```text
Environment Variables
        │
        ▼
config/user.conf
        │
        ▼
config/default.conf
```

This allows:

- sensible project defaults
- local machine customization
- CI/CD overrides
- temporary runtime overrides

Example:

```bash
BACKUP_DIR=/tmp/framework-backups ./scripts/backup.sh
```

No repository files need to be modified for temporary configuration changes.

## 🧰 Available Utilities

| Script             | Description                                                                                                                     |
| ------------------ | ------------------------------------------------------------------------------------------------------------------------------- |
| `backup.sh`        | Create timestamped backups of supported configuration files.                                                                    |
| `check-project.sh` | Validate repository structure and required project files.                                                                       |
| `repo-clean.sh`    | Remove temporary development artifacts safely.                                                                                  |
| `doctor.sh`        | Diagnose framework and workstation health.                                                                                      |
| `install.sh`       | Install framework utilities into the local environment.                                                                         |
| `mac-routine.sh`   | Run topgrade, mo clean, brew doctor and brew cleanup in order, measure root/gem drift, and prove node links and MCP handshakes. |
| `restore.sh`       | Restore the most recent configuration backup.                                                                                   |
| `shell-quality.sh` | Run Bash validation, ShellCheck, and formatting checks.                                                                         |
| `sync.sh`          | Verify synchronization with the remote Git repository.                                                                          |
| `uninstall.sh`     | Remove framework utilities from the local system.                                                                               |
| `update.sh`        | Update an installed framework and perform validation.                                                                           |

## 💎 Ruby and Homebrew: Three Rules

These exist because of a real event on **2026-09-16**. A RubyGems **4.0.21**
source tree — 591 files — was written into
`/opt/homebrew/lib/ruby/site_ruby/4.0.0/` with **root ownership**, at
`2026-09-16 14:48:56`. Homebrew's Ruby ships **4.0.20**, so that tree was an
override, not part of the keg. The root-owned files then blocked `brew link`
and `brew cleanup`, and the weekly routine could not finish.

**Which process issued that command is still unproven.** The zsh history has no
timestamps, its oldest per-session file begins 25 Sep, and macOS keeps no sudo
log. Do not repeat that claim as fact.

<details>
<summary><b>Click to Open the Diagram</b></summary>

**The three rules, the guard and the harness check**

### 1. Never Use `sudo` with `gem` or `brew`

```bash
brew install <name>     # yes
sudo gem install <name> # never: writes into /opt/homebrew as root
```

Homebrew owns Ruby's gems. `sudo gem` and `sudo brew` are refused by
`~/.config/zsh/guard.zsh`, which is loaded from `~/.zshrc`.

> **What the guard does NOT protect.** It covers commands **typed in an
> interactive shell**. It does **not** cover topgrade. Topgrade calls
> `/usr/bin/sudo -E -H .../gem update --system` as a **subprocess**: no shell
> function is inherited into it, so nothing in `guard.zsh` can stop it. Topgrade
> is protected by two other things, and only by those two:
>
> 1. `~/.config/topgrade.toml` disables the `gem` and `ruby_gems` steps.
> 2. `mac-routine.sh` records root-owned counts and `gem -v` between every step
>    and stops the routine if either changes.
>
> Any other program that shells out to sudo needs the same treatment.

If a root-owned file appears anyway, the fix — which needs your password — is:

```bash
sudo find /opt/homebrew -user root -exec chown -h "$(whoami)":admin {} +
```

### 2. Never Run `gem update --system`

Against a Homebrew Ruby it installs a whole RubyGems source tree into
`site_ruby`, shadowing the one the keg ships. It is also the command the
interpreter's `ruby_gems` step runs under sudo.

Homebrew's Ruby ships RubyGems with the keg. Upgrade gems individually with
`gem install <name>`; upgrade Ruby with `brew upgrade ruby`.

If an override does appear, move it aside rather than deleting it:

```bash
TS=$(date +%Y%m%d-%H%M%S); mkdir -p ~/Developer/Backups/site_ruby-stale-$TS
mv /opt/homebrew/lib/ruby/site_ruby/* ~/Developer/Backups/site_ruby-stale-$TS/
## undo: mv ~/Developer/Backups/site_ruby-stale-$TS/* /opt/homebrew/lib/ruby/site_ruby/
```

### 3. Run the Routine Through `mac-routine.sh`

```bash
mac-routine.sh          # the real thing
mac-routine.sh --dry-run # measure only
```

It runs **topgrade → mo clean → brew doctor → brew cleanup** and, between
every step, records two numbers: how many files under `/opt/homebrew` and
`~/.gem` are owned by root, and what `gem -v` reports. If root ownership
changes, or `gem -v` changes to a version the active Ruby does **not** ship
(a `site_ruby` override), it **stops**: it prints the step responsible, the
new files, and the fix command, and nothing after that step runs. If `gem -v`
changes while still matching what the active Ruby ships — a legitimate
`brew upgrade ruby` keg move — it reports the change and **continues**; the
final health report decides whether the new keg left anything dangling.

At the end it runs the full health report and exits with its code: `0`
everything clean, `1` the report printed a FAIL (damage existed or appeared),
`2` usage error, `3` the routine stopped mid-way. Damage present **before**
the run is therefore reported, not waved through.

It also records the node link state before topgrade, re-links the node keg
(`brew link --overwrite node`) if topgrade or `brew cleanup` leaves it
unlinked, and stops the OpenCode background service around `mo clean` so the
cleaner cannot delete a temp directory the service is still watching. The
final verdict is taken from a second `brew doctor` run after cleanup: if the
first doctor found a problem that cleanup fixed, the routine prints a WARN;
if the problem remains, it is a FAILED step. The one exception is Homebrew's
tap-name notice: when the only warnings say a tapped formula or cask shares a
name with core, the routine prints an INFO line naming them and does not fail,
because those notices are for Homebrew maintainers and the taps stay installed.
Any other warning still fails the step. topgrade's `node` step is disabled
so Homebrew stays the only manager of its own node/npm; its `pipx` step is
disabled because pipx manages no packages here. The last line is
`PASS  node, npx linked and MCP handshakes pass` (or `FAIL` with the reason).
The handshake probe runs every enabled local MCP server from a clean
environment; set `MAC_ROUTINE_MCP_CHECK` to another executable to replace that
probe.

It never calls `sudo`. It passes topgrade `--no-ask-retry` so the
"Retry? (y)es/(N)o/(s)hell/(q)uit" prompt cannot hang it, and adds
`--disable containers` when no container runtime is answering. The macOS
system-update step is disabled (`--disable system`): a recorded run had it
auto-consent through `--yes` to downloading a full macOS upgrade and prompt
for a password mid-routine. An OS upgrade is a deliberate decision, not part
of this routine.

If you press Ctrl-C during topgrade, topgrade itself asks the Retry? (y)es/(N)o/(s)hell/(q)uit question and waits for you; answer N to stop.

The `mo clean` step empties the Trash when its process has Full Disk Access.
Before it runs, the bin-guard stashes unexpired `REMOVE-AFTER-YYYY-MM-DD
<name>` items out of the Trash and restores them afterwards; if the Bin
cannot be listed (macOS privacy denial) the routine skips the Trash cleanup
rather than emptying it unprotected. An expired `REMOVE-AFTER-*` item is
emptied with the rest. No behaviour change was needed: the existing guard and
documentation already covered this.

Two prompts can still appear, and both are yours to answer: `mo clean`'s
admin check, and a Homebrew cask upgrade asking for your password to remove
an app's auto-update service. The routine waits for you — a recorded run
sat at that password prompt for 45 minutes (VS Code, 2026-11-11), which is
where a "48-minute" routine actually goes. Run the routine when you can be
at the keyboard.

#### Bypassing the Guard

The guard is bypassed with an explicit environment variable, deliberately and
per-invocation:

```bash
ALLOW_RISKY_GEM=1 sudo gem install <name>
```

Run `bash ~/Developer/Workstation-Checks-And-Automation/scripts/verify-setup.sh` afterwards and read the
**Ruby/gem health** section.

#### What the Harness Checks

`lib/ruby_gem_health.sh` is the single implementation, used by
`verify-setup.sh`, by `mac-routine.sh` between steps, and by
`tests/ruby-gem-guard.bats`. It reports:

| Verdict | Condition                                                                                                             |
| ------- | --------------------------------------------------------------------------------------------------------------------- |
| FAIL    | any root-owned file under `/opt/homebrew` or `~/.gem`                                                                 |
| FAIL    | `gem -v` differs from the RubyGems version the active Homebrew Ruby ships (means a `site_ruby` override)              |
| FAIL    | `site_ruby` contains files (an empty directory is healthy)                                                            |
| FAIL    | `brew doctor` reports an unlinked or unreadable keg                                                                   |
| FAIL    | a `~/.gem` plugin points at a path that no longer exists, or a `~/.gem` command's shebang names a missing interpreter |
| WARN    | two versions of the same gem inside `~/.gem` (Homebrew's bundled/default gems are excluded by design)                 |
| INFO    | the interpreter `~/.gem/ruby/*/bin` points at                                                                         |

Every FAIL prints the exact fix. **The harness never runs `sudo`** — it prints
the command and you run it.

</details>

## 🔄 Development Workflow

Every contribution should follow the same engineering workflow.

<details>
<summary><b>Click to Open the Diagram</b></summary>

```mermaid
%%{init: {'flowchart': {'nodeSpacing': 40, 'rankSpacing': 50, 'padding': 16}}}%%
flowchart LR
  A["📋 Plan"] --> B["⚒️ Implement"] --> C["✅ Validate"] --> D["🧪 Test"] --> E["🔍 Review"] --> F["💾 Commit"]
```

</details>

The objective is to maintain a repository where every change is reproducible, reviewable, and well documented.

## ⌨️ Development Commands

The project uses a Makefile to simplify routine tasks.

| Command       | Purpose                            |
| ------------- | ---------------------------------- |
| `make all`    | Execute the complete quality gate. |
| `make test`   | Run the Bats test suite.           |
| `make lint`   | Run ShellCheck validation.         |
| `make doctor` | Execute workstation diagnostics.   |
| `make check`  | Verify repository structure.       |

Before every commit, run:

```bash
make all
```

Before committing, `make check` is a quick read-only structure check. Verified locally:

```bash
make check
```

```text
[PASS] Repository structure verified.
```

## 🧪 Automated Testing

Behavioral testing is implemented using Bats.

Current coverage includes:

- Backup
- Restore
- Installation
- Update
- Uninstall
- Doctor
- Cleanup
- Repository verification
- Configuration
- Shell quality
- Repository synchronization

Current status:

- **`make test` passes with zero failures**

## 🤖 Continuous Integration

The `Shell Quality` workflow (`.github/workflows/quality.yml`) runs on pushes to
`main` and on pull requests targeting `main`. New commits supersede older runs of
the same pull request; runs on `main` are never cancelled.

One job, `Shell Quality Checks`, runs on two pinned runners: `ubuntu-24.04` and
`macos-15`, with `fail-fast` disabled so both complete even if one fails. Ubuntu
installs pinned versions of ShellCheck, shfmt, Bats and zsh; macOS installs them
with Homebrew and asserts the expected versions.

The steps are:

- Bash syntax validation (`bash -n`) of `scripts/` and `templates/`
- ShellCheck static analysis (`shellcheck -x`) of the same files
- shfmt formatting verification (`shfmt -d -i 4 -ci`)
- zsh syntax validation of `templates/guard.zsh`
- On macOS, the full Bats suite under the bash 3.2 shipped as `/bin/bash`
- The Bats suite, followed by `make check` and `make doctor`

Both legs must pass before a pull request is ready to merge.

## 📚 Documentation

Detailed project documentation is available in the `docs/` directory.

Included documentation:

- Architecture
- Changelog
- Coding Standards
- Code Review Checklist
- Commit Convention
- Security Policy

## 🗺️ Roadmap

### Future Enhancements

Future enhancements may include:

- Additional workstation automation
- Expanded backup support
- Cross-platform compatibility
- Enhanced diagnostics
- More behavioral tests
- Plugin-style utility extensions

The project will continue to prioritize maintainability, modularity, and engineering quality over rapid feature growth.

## 🤝 Contributing

Contributions are welcome.

Please review:

- `CONTRIBUTING.md`
- `CODE_OF_CONDUCT.md`
- `SECURITY.md`

Before submitting a Pull Request, ensure:

```bash
make all
```

passes successfully.

## 📄 License

This project is licensed under the MIT License.

See the `LICENSE` file for details.

## 🙏 Acknowledgements

Developer Workstation Framework was built with a strong emphasis on software engineering principles rather than simple shell scripting.

The project focuses on:

- Clean architecture
- Maintainable Bash code
- Reusable libraries
- Automated quality validation
- Documentation-first development
- Continuous improvement

If you find the project useful, consider starring the repository and sharing feedback through GitHub Issues or Pull Requests.
