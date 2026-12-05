# Rebase workflow — keeping the non-GTNH fixes on top of GTNH

This repository has two kinds of branches:

| Branch | Meaning |
|---|---|
| `master` | **Mirror of GTNH** (`upstream/master`, i.e. `GTNewHorizons/Railcraft`). Never commit your own work here. |
| `gtnh-compat` | The non-GTNH restoration work (6 commits) **on top of** `master`. This is what gets built and dropped into the modpack. |

Remotes:
- `origin` → `https://github.com/MrFuzzihead/Railcraft.git` (your fork)
- `upstream` → `https://github.com/GTNewHorizons/Railcraft.git` (GTNH)

---

## One-time setup

```bash
git config rerere.enabled true
git config rerere.autoupdate true      # auto-apply recorded conflict resolutions
```

`rerere` remembers how you resolved a conflict and replays it on the next rebase, which makes
repeated GTNH updates much less painful. The helper scripts set this for you too.

---

## Whenever GTNH pushes a new release

### Option A — script (recommended)

Windows:
```bat
scripts\rebase-gtnh.bat
```
Git Bash / Linux / macOS:
```bash
bash scripts/rebase-gtnh.sh
```

The script fetches `upstream`, rebases `gtnh-compat` onto `upstream/master`, runs
`./gradlew build`, pushes `gtnh-compat` to `origin` with `--force-with-lease` (only if the
rebase *and* the build succeeded), and prints the release jar path.

Knobs (env vars): `PUSH=0` skips publishing, `FEATURE_BRANCH` / `UPSTREAM_REMOTE` /
`FORK_REMOTE` override the defaults.

```bash
PUSH=0 bash scripts/rebase-gtnh.sh     # rebase + build, publish nothing
```

### Option B — manual

```bash
git fetch upstream --prune
git switch gtnh-compat
git rebase upstream/master        # or: git rebase <release-tag>
./gradlew build
```

---

## Picking the jar for the modpack

`./gradlew build` writes to `build/libs/`. There are several jars:

| File | Use |
|---|---|
| `Railcraft-<version>.jar` | **This is the one.** Drop into `mods/`. |
| `Railcraft-<version>-dev.jar` | Dev/deobfuscated — do not ship. |
| `Railcraft-<version>-sources.jar` | Sources — do not ship. |
| `Railcraft-<version>-api.jar` | API — do not ship. |
| `Railcraft-<version>-dirty*.jar` | Built with uncommitted/untracked files — ignore; rebuild on a clean tree. |

The version string is `<GTNH-version>-<branch>.<n>+<sha>` (e.g. `9.17.34-gtnh-compat.7+2c5f9e375b`); the
`<n>`/`<sha>` are just this fork's commits.

> Tip: build on a clean working tree (`git status`) so you get a non-`dirty` jar.

---

## Optional — keep the fork's `master` current

`master` is a pure mirror. To update it on your fork after a GTNH release:

```bash
git fetch upstream --prune
git switch master
git merge --ff-only upstream/master
git push origin master
```

Then rebase the feature branch (Option A/B above). Option A publishes it for you; by hand:

```bash
git push --force-with-lease origin gtnh-compat
```

(`--force-with-lease` is required because rebasing rewrites the feature commits.)

---

## If a rebase hits a conflict

1. Resolve the conflicting files.
2. `git add <files>`
3. `git rebase --continue`
4. To bail out: `git rebase --abort` (returns to the pre-rebase state; the pushed
   `origin/gtnh-compat` is always a safe fallback).

Likely conflict spots (all are additive/gated, so usually trivial):
- `ModuleFactory` — the large commented-out Blast Furnace block.
- `EnumMachineAlpha` / `EnumMachineBeta` — `getToolTip` / `getLocalizationTag`.
- `TileBlastFurnace` — auto fuel input.
- `SteamBoiler.getHeatLevel`.
- `src/main/resources/assets/railcraft/lang/*.lang` — the `.classic.*` keys sit next to
  GTNH's own keys; keep both sides.

---

## Duplicate commits ("conflict storm" on every rebase)

Symptom: the rebase stops on dozens of `lang/*.lang` files (all `UU`), plus `TileBlastFurnace`,
`ModuleFactory`, `LegacyBlastFurnaceRecipes`, `GTNH_FORK_AUDIT.md` — and the failing commit is a
message that already exists further down the log. Retrying hits the same wall, `rerere` does not
help.

Cause: a merge commit inside `upstream/master..gtnh-compat`. It comes from **`git pull`**
(or an IDE "Sync") after a rebase has been pushed: your local pre-rebase commits get merged
back in, so the branch carries two copies of every commit (old base + new base). Rebasing then
replays both copies on top of content that already contains them.

Rule: **never `git pull` this branch.** Update with `git fetch` + `git rebase` / `git reset`.
The rebase scripts now refuse to start in this state and print the fix.

Fix (keeps one copy of each commit):

```bash
# 1. Inspect: the range must contain no merges and no repeated subjects
git log --graph --oneline --decorate -25 gtnh-compat
git rev-list --merges upstream/master..gtnh-compat
git log --format='%s' upstream/master..gtnh-compat | sort | uniq -d

# 2. Park the broken state, then flatten onto the tip of the clean single chain
git tag backup/gtnh-compat-merge-mess gtnh-compat
git reset --hard <clean chain tip>
git rebase upstream/master

# 3. Verify, build, publish
./gradlew build
git push --force-with-lease origin gtnh-compat
```

Which chain is clean? Both copies usually contain identical patches (only the base differs),
so pick either tip — then confirm nothing was lost:

```bash
# diff of the flattened branch vs upstream must be your restoration work only
git diff --stat upstream/master gtnh-compat
# old-tip -> new-tip must contain upstream's own changes only
git diff <old-tip> <new-tip>
```
