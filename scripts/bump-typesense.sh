#!/usr/bin/env bash
# Move the newest tested Typesense release to another version everywhere it is
# pinned: the Docker Compose default, the CI e2e matrix, the e2e test default,
# the README and docs/testing.md. The older release CI also tests is left alone.
#
#   scripts/bump-typesense.sh --check    # print current=, latest= and newer=true|false
#   scripts/bump-typesense.sh 30.2       # bump to 30.2
#
# "latest" is the latest stable GitHub release of typesense/typesense, and its
# Docker image tag must exist. Every edit must match: a reworded file fails the
# script instead of being skipped. The weekly typesense-release workflow runs
# --check, then the bump. Needs curl and jq; set GH_TOKEN to avoid rate limits.
set -euo pipefail
cd "$(dirname "$0")/.."

current() {
  sed -n 's/.*TYPESENSE_VERSION:-\([0-9][0-9.]*\)}.*/\1/p' docker-compose.yml
}

latest() {
  local auth=() tag
  [[ -n ${GH_TOKEN:-} ]] && auth=(-H "Authorization: Bearer $GH_TOKEN")
  tag=$(curl -fsSL "${auth[@]}" https://api.github.com/repos/typesense/typesense/releases/latest | jq -r .tag_name)
  tag=${tag#v}
  [[ $tag =~ ^[0-9]+\.[0-9]+$ ]] || { echo "unexpected latest release tag: $tag" >&2; exit 1; }
  curl -fsS -o /dev/null "https://hub.docker.com/v2/repositories/typesense/typesense/tags/$tag" \
    || { echo "typesense/typesense:$tag is not on Docker Hub yet" >&2; exit 1; }
  echo "$tag"
}

# newer A B: true when B is a higher version than A.
newer() {
  [[ $1 != "$2" && $(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1) == "$2" ]]
}

# replace FILE FROM TO: replace every occurrence of the literal FROM.
replace() {
  local file=$1 from=$2 to=$3
  grep -qF -- "$from" "$file" || { echo "$file: '$from' not found" >&2; exit 1; }
  FROM=$from TO=$to perl -pi -e 's/\Q$ENV{FROM}\E/$ENV{TO}/g' "$file"
}

old=$(current)
[[ -n $old ]] || { echo "docker-compose.yml: no TYPESENSE_VERSION default found" >&2; exit 1; }

case ${1:-} in
  --check)
    new=$(latest)
    echo "current=$old"
    echo "latest=$new"
    if newer "$old" "$new"; then echo "newer=true"; else echo "newer=false"; fi
    ;;
  [0-9]*)
    new=$1
    [[ $new =~ ^[0-9]+\.[0-9]+$ ]] || { echo "version must look like 30.2" >&2; exit 1; }
    newer "$old" "$new" || { echo "$new is not newer than $old" >&2; exit 1; }
    replace docker-compose.yml "TYPESENSE_VERSION:-$old}" "TYPESENSE_VERSION:-$new}"
    replace .github/workflows/ci.yml "typesense: [\"$old\", " "typesense: [\"$new\", "
    replace tests/e2e.rs "unwrap_or_else(|_| \"$old\"" "unwrap_or_else(|_| \"$new\""
    replace tests/e2e.rs "CI runs $old and" "CI runs $new and"
    replace tests/e2e.rs "and $old are tested" "and $new are tested"
    replace README.md "%7C%20$old-" "%7C%20$new-"
    replace README.md "against Typesense $old and" "against Typesense $new and"
    replace docs/testing.md "(default $old)" "(default $new)"
    replace docs/testing.md "($old by default" "($new by default"
    replace docs/testing.md "CI runs $old and" "CI runs $new and"
    replace docs/testing.md "Typesense \`$old\` and" "Typesense \`$new\` and"
    echo "Typesense $old -> $new"
    ;;
  *)
    sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
    ;;
esac
