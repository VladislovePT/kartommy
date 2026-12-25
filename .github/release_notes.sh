#!/bin/sh
# Lists what was merged in a range of commits, newest first. A merged pull
# request has its title below the first line.
git rev-list --first-parent "$1" | while read -r commit; do
  title=$(git log -1 --format=%s "$commit")
  case $title in
    'Merge pull request '*) title=$(git log -1 --format=%b "$commit" | head -n 1) ;;
  esac
  echo "- $title"
done
