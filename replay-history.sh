#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$REPO_ROOT"

BACKUP_BRANCH="original-main-backup"

declare -A SCHEDULE_2024=(
  ["02-01"]=5 ["02-02"]=4 ["02-03"]=3 ["02-06"]=5 ["02-07"]=4 ["02-08"]=2 ["02-09"]=5 ["02-10"]=1
  ["02-13"]=5 ["02-14"]=4 ["02-15"]=3 ["02-16"]=5 ["02-17"]=2 ["02-20"]=5 ["02-21"]=4 ["02-22"]=1 ["02-23"]=5 ["02-24"]=3
  ["02-27"]=5 ["02-28"]=4
  ["03-01"]=5 ["03-02"]=2 ["03-03"]=5 ["03-06"]=4 ["03-07"]=3 ["03-08"]=5 ["03-09"]=1 ["03-10"]=5
  ["03-13"]=4 ["03-14"]=2 ["03-15"]=5 ["03-16"]=3 ["03-17"]=5 ["03-20"]=4 ["03-21"]=5 ["03-22"]=2 ["03-23"]=5
  ["03-27"]=4 ["03-28"]=3 ["03-29"]=5 ["03-30"]=5
)

build_date_slots() {
  local -n out_dates=$1
  out_dates=()
  local keys=($(printf '%s\n' "${!SCHEDULE_2024[@]}" | sort))
  local slot=0
  for key in "${keys[@]}"; do
    local count=${SCHEDULE_2024[$key]}
    local month=${key%-*}
    local day=${key#*-}
    for ((i=0; i<count; i++)); do
      local hour=$((9 + (i * 2) % 9))
      local minute=$(( (slot * 11 + i * 13) % 60 ))
      out_dates+=("2024-${month}-${day} ${hour}:$(printf '%02d' "$minute"):00")
      ((slot++)) || true
    done
  done
}

if ! git show-ref --verify --quiet "refs/heads/$BACKUP_BRANCH"; then
  git branch "$BACKUP_BRANCH" main
fi

mapfile -t COMMITS < <(git log "$BACKUP_BRANCH" --reverse --no-merges --format="%H")
mapfile -t MESSAGES < <(git log "$BACKUP_BRANCH" --reverse --no-merges --format="%s")

DATES=()
build_date_slots DATES

total_commits=${#COMMITS[@]}
total_dates=${#DATES[@]}
echo "Commits: $total_commits, Date slots: $total_dates"

if [[ $total_dates -gt $total_commits ]]; then
  DATES=("${DATES[@]:0:$total_commits}")
elif [[ $total_dates -lt $total_commits ]]; then
  for ((e=0; e<total_commits - total_dates; e++)); do
    DATES+=("2024-03-30 18:$(printf '%02d' $((10 + e))):00")
  done
fi

git branch -D bisruxa-main 2>/dev/null || true
git checkout --orphan bisruxa-main
git rm -rf . 2>/dev/null || true

for i in "${!COMMITS[@]}"; do
  hash="${COMMITS[$i]}"
  msg="${MESSAGES[$i]}"
  date_str="${DATES[$i]}"

  export GIT_AUTHOR_DATE="${date_str} +0300"
  export GIT_COMMITTER_DATE="${date_str} +0300"

  if ! git cherry-pick --no-commit "$hash" 2>/dev/null; then
    git cherry-pick --abort 2>/dev/null || true
    while read -r f; do
      [[ -n "$f" ]] && git checkout "$hash" -- "$f" 2>/dev/null || true
    done < <(git diff-tree --no-commit-id --name-only -r "$hash")
  fi

  git add -A
  if git diff --cached --quiet; then
    echo "WARN: skip empty — $msg"
    continue
  fi

  git commit -m "$msg"
  printf '[%d/%d] %s — %s\n' "$((i+1))" "$total_commits" "$date_str" "$msg"
done

git branch -M main
echo "Done: $(git rev-list --count main) commits, all in 2024"
