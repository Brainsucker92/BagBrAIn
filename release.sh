#!/bin/bash
# Builds the package of the last commit, see "Releases" in docs/DEVELOPMENT.md.
#   ./release.sh          runs the tests and builds dist/BagBrAIn-<version>.zip
#   ./release.sh publish  the same, then the tag and the release on GitHub
set -euo pipefail
cd "$(dirname "$0")"
fail() { echo "No release: $*" >&2; exit 1; }

version=$(git show HEAD:BagBrAIn/BagBrAIn.toc | tr -d '\r' | sed -n 's/^## Version: //p')
[ -n "$version" ] || fail "no version in BagBrAIn.toc"
tag=v$version zip=$PWD/dist/BagBrAIn-$version.zip
notes=$(git show HEAD:CHANGELOG.md | awk -v v="## $version" '$0 == v { on = 1; next } /^## / { on = 0 } on')
[ -n "${notes//[[:space:]]/}" ] || fail "nothing about $version in CHANGELOG.md"
[ -z "$(git status --porcelain)" ] || fail "there are changes that are not committed"
[ -z "$(git ls-remote --tags origin "refs/tags/$tag")" ] || fail "$tag exists already, raise the version in BagBrAIn.toc"

work=$(mktemp -d -p "${XDG_RUNTIME_DIR:-/tmp}")
trap 'rm -rf "$work"' EXIT
tests=(tests/test_*.lua) pids=() failed=()
for t in "${tests[@]}"; do lua5.1 "$t" > "$work/$(basename "$t").log" 2>&1 & pids+=($!); done
for i in "${!pids[@]}"; do wait "${pids[i]}" || failed+=("${tests[i]}"); done
for t in "${failed[@]}"; do echo "$t:"; tail -n 5 "$work/$(basename "$t").log"; done
[ ${#failed[@]} = 0 ] || fail "a test has failed"
echo "${#tests[@]} test files passed"

git archive HEAD BagBrAIn LICENSE | tar -x -C "$work"
mv "$work/LICENSE" "$work/BagBrAIn/LICENSE.txt"
mkdir -p dist
rm -f "$zip"
(cd "$work" && zip -qr "$zip" BagBrAIn)
echo "Built $zip"
[ "${1:-}" = publish ] || exit 0

git fetch -q origin main
[ "$(git branch --show-current)" = main ] || fail "not on main"
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || fail "main is not the same as on GitHub, push first"
[ -n "$(git tag -l "$tag")" ] || git tag -a "$tag" -m "BagBrAIn ${version/-/ }"
[ "$(git rev-parse "$tag^{commit}")" = "$(git rev-parse HEAD)" ] || fail "$tag is on another commit"
git push -q origin "$tag"
pre=(); case $version in *-*) pre=(--prerelease) ;; esac
gh release create "$tag" "$zip" --verify-tag --title "BagBrAIn ${version/-/ }" "${pre[@]}" --notes "$notes

**Installation:** download \`BagBrAIn-$version.zip\` below (not \"Source code\"), unpack it into \`Interface/AddOns\` and restart the game completely.

All commands are in the [manual](https://github.com/Brainsucker92/BagBrAIn/blob/$tag/docs/MANUAL.md).

BagBrAIn is free. If you would like to give me a gift anyway: [Support](https://github.com/Brainsucker92/BagBrAIn#support)."
