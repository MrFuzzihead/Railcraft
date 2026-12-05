#!/usr/bin/env bash
# Rebase the non-GTNH restoration branch onto the latest GTNH master and build the mod.
# Run from the repository root:  bash scripts/rebase-gtnh.sh
set -euo pipefail

FEATURE="${FEATURE_BRANCH:-gtnh-compat}"
UPSTREAM="${UPSTREAM_REMOTE:-upstream}"
FORK="${FORK_REMOTE:-origin}"
PUSH="${PUSH:-1}"        # PUSH=0 to rebase+build without publishing

git config rerere.enabled true
git config rerere.autoupdate true

echo "==> Fetching ${UPSTREAM} and ${FORK}"
git fetch "$UPSTREAM" --prune
git fetch "$FORK" --prune

echo "==> Rebasing ${FEATURE} onto ${UPSTREAM}/master"
git switch "$FEATURE"

# Guard: a merge commit or duplicated commit subjects in the feature range means the
# branch was 'git pull'ed instead of rebased. Rebasing that replays both copies of every
# commit and produces a conflict storm (lang files, TileBlastFurnace, ModuleFactory...).
MERGE_COMMITS=$(git rev-list --merges "${UPSTREAM}/master..${FEATURE}" || true)
DUPES=$(git log --format='%s' "${UPSTREAM}/master..${FEATURE}" | sort | uniq -d || true)
if [ -n "$MERGE_COMMITS" ] || [ -n "$DUPES" ]; then
    echo "ERROR: ${FEATURE} contains merge commits and/or duplicated commits above ${UPSTREAM}/master:"
    [ -n "$MERGE_COMMITS" ] && git --no-pager log --oneline --merges "${UPSTREAM}/master..${FEATURE}"
    [ -n "$DUPES" ] && printf 'duplicate subject: %s\n' "$DUPES"
    cat <<'EOT'

Do not rebase this state. Flatten it first, keeping one copy of each commit:
  git tag backup/gtnh-compat-broken            # safety net
  git reset --hard <last commit of the clean, single chain>
  git rebase upstream/master
Then re-run this script. See REBASE_WORKFLOW.md -> "Duplicate commits" .
EOT
    exit 1
fi

git rebase "${UPSTREAM}/master"

echo "==> Building"
./gradlew build

if [ -n "$(git status --porcelain)" ]; then
    echo "WARNING: working tree is not clean; the jar will have a '-dirty' suffix."
fi

# Only reached when the rebase and the build both succeeded (set -e).
if [ "$PUSH" = "1" ]; then
    echo "==> Pushing ${FEATURE} to ${FORK} (force-with-lease)"
    AHEAD=$(git rev-list --count "${FORK}/${FEATURE}..${FEATURE}" 2>/dev/null || echo "?")
    FORK_AHEAD=$(git rev-list --count "${UPSTREAM}/master..${FEATURE}")
    if [ "$AHEAD" = "0" ]; then
        echo "    ${FORK}/${FEATURE} already up to date; nothing to publish."
    else
        git push --force-with-lease "$FORK" "$FEATURE"
        echo "    ${FORK}/${FEATURE} -> $(git rev-parse --short "${FORK}/${FEATURE}") (${FORK_AHEAD} fork commits on ${UPSTREAM}/master)"
    fi
else
    echo "==> Skipping push (PUSH=0)."
    echo "    Manual: git push --force-with-lease ${FORK} ${FEATURE}"
fi

echo
NEWEST=$(ls -1t build/libs/*.jar 2>/dev/null | grep -vE -- '(-dev|-sources|-api)\.jar$' | head -1 || true)
echo "==> Newest release jar: ${NEWEST:-<none>}"
echo "    (full list: build/libs/)"
echo
echo "Copy that jar into your modpack's mods/ folder."
