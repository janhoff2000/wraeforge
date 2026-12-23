# Contributing to Wraeforge

Bug reports, feature ideas, docs improvements and pull requests are welcome.
Search [existing issues](https://github.com/janhoff2000/wraeforge/issues) first.
If someone has reported the same problem, add your example or reproduction steps there.

## How decisions are made

I decide which features ship, how Wraeforge looks and works, and how the code fits
together. I plan releases separately, so an open issue doesn't mean a change is scheduled.

For a new feature, a visual redesign or a large refactor, start with a
[feature request](https://github.com/janhoff2000/wraeforge/issues/new/choose).
Describe what you're trying to do and where you get stuck. Discussing the idea first
can save you work. For a small fix, feel free to open a pull request directly.

I may merge a pull request as submitted, ask for changes, adapt all or part of it,
solve the problem another way, or decline it. Even when a change passes every check,
I may decide it doesn't fit Wraeforge. A clear example of the problem is useful either way.

## Report a problem

Include the Wraeforge version, steps to reproduce, and what you expected to happen.
If numbers differ from Path of Building, compare the same build and settings and include
the PoB version. A small public example is ideal. Saved builds, codes, screenshots and
logs can expose character names, account names or local paths. Check them before sharing.
Keep private reference builds in the ignored `tests/reference/local/` folder.

## Run the desktop app on Windows

Install Git, [Bun](https://bun.sh/) (CI uses 1.4.5), and the
[Tauri Windows prerequisites](https://v2.tauri.app/start/prerequisites/), including
MSVC C++ Build Tools, WebView2 and stable Rust with the MSVC toolchain.

Fork [Wraeforge](https://github.com/janhoff2000/wraeforge/fork) on GitHub.
In PowerShell, replace YOUR-USERNAME with your GitHub handle and choose a branch name
that describes the change.

```powershell
git clone --branch dev --recurse-submodules https://github.com/YOUR-USERNAME/wraeforge.git
cd wraeforge
git remote add upstream https://github.com/janhoff2000/wraeforge.git
git switch -c fix/tree-search
rustup component add clippy
cd app
bun install --frozen-lockfile
bun tauri dev
```

If you already have a clone, start a new branch from the latest upstream `dev`.
Run `git submodule update --init engine/pob2` from the repository root after switching
branches to load the pinned engine version.

## Make a focused change

- Keep game calculations in the PoB engine. Send changes to `engine/pob2` to
  [PoB upstream](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2).
  Wraeforge's Lua integration lives in `crates/wraeforge-core/lua/api.lua`.
- Keep UI code in `app/src/`. Use the existing layout and text components.
  Edit Rust command types at their source. The `bindings_are_current` test regenerates
  `app/src/bindings.ts`. Review the generated diff and rerun verification.
- Use Bun for JavaScript dependencies and scripts. Follow the [project conventions](AGENTS.md)
  and include a regression test where practical.

## Check your work

From the repository root, run the same checks as the Windows CI job.

```powershell
bun scripts/verify.ts
```

This checks repository rules, Clippy, Rust tests, TypeScript and linting.
For UI changes, install Node.js for Playwright and run the [browser smoke tests](docs/browser-smoke-tests.md).

```powershell
cd app
bun x playwright install chromium
bun run smoke
```

The browser tests use recorded engine responses. Check native behavior such as saving
and reopening a build in the Windows app. Mention any checks you couldn't run.

## Send a pull request

Commit your changes and run `git push -u origin HEAD` from your branch.
Open a pull request from your fork into **janhoff2000/wraeforge → dev**.
Link the issue if there is one, explain how to reproduce the result, and include
before and after screenshots for visual changes. Push follow-up commits to the same branch.

On pushes and pull requests to `dev`, GitHub Actions checks the marketing site
when files under `website/` change. Changes outside that folder trigger Windows
verification and Chromium smoke tests. Changes in both areas trigger both workflows.
A maintainer may need to approve the first CI run from a fork.
Maintainers handle releases from `dev` to `main`.

Contributions are welcome under the project's [MIT license](LICENSE).
