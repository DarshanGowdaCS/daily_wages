#!/usr/bin/env bash
# Zero-old-brand scan. Exits non-zero if any match remains.
# The pattern is assembled from fragments so this script does not contain the literal old name.
# Scans: file/folder names, text and binary contents, and inside zip-like and gzip archives.
# Excludes only the .git directory (history is not rewritten).
set -u
cd "$(dirname "$0")/.."

A='ka'; B='am'; C='no'; D='w'
RE="${A}${B}[ _-]?${C}${D}|${A}${B}_?${C}${D}"
NAME_RE="${A}${B}"
hits=0

echo "== file and folder names =="
n=$(find . -path ./.git -prune -o -iname "*${NAME_RE}*" -print 2>/dev/null | wc -l | tr -d ' ')
find . -path ./.git -prune -o -iname "*${NAME_RE}*" -print 2>/dev/null | head -20
hits=$((hits + n))

echo "== file contents (text and binary) =="
n=$(grep -rlaiE "$RE" . --exclude-dir=.git 2>/dev/null | wc -l | tr -d ' ')
grep -rlaiE "$RE" . --exclude-dir=.git 2>/dev/null | head -50
hits=$((hits + n))

echo "== inside archives (zip family, gzip) =="
while IFS= read -r f; do
  case "$f" in
    *.zip|*.pptx|*.docx|*.xlsx|*.apk|*.aab|*.jar|*.aar)
      if unzip -p "$f" 2>/dev/null | grep -aiqE "$RE"; then echo "ARCHIVE HIT: $f"; hits=$((hits + 1)); fi
      if unzip -Z1 "$f" 2>/dev/null | grep -aiqE "$RE"; then echo "ARCHIVE ENTRY NAME HIT: $f"; hits=$((hits + 1)); fi ;;
    *.gz|*.tgz)
      if gunzip -c "$f" 2>/dev/null | grep -aiqE "$RE"; then echo "GZIP HIT: $f"; hits=$((hits + 1)); fi ;;
  esac
done < <(find . -path ./.git -prune -o -type f \( -name '*.zip' -o -name '*.pptx' -o -name '*.apk' -o -name '*.aab' -o -name '*.jar' -o -name '*.aar' -o -name '*.gz' -o -name '*.tgz' \) -print 2>/dev/null)

echo "== total matches: $hits =="
[ "$hits" -eq 0 ]
