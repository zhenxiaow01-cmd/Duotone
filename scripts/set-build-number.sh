#!/usr/bin/env bash
set -euo pipefail

BUILD_NUM=$(git rev-list --count HEAD 2>/dev/null || echo "1")
if [ -n "${TARGET_BUILD_DIR:-}" ] && [ -n "${INFOPLIST_PATH:-}" ]; then
  PLIST="$TARGET_BUILD_DIR/$INFOPLIST_PATH"
  if [ -f "$PLIST" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUM" "$PLIST" || true
  fi
fi
