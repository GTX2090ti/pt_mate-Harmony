set -e
SRC=/d/DSHX/_inappwebview_102
DST=/d/DSHX/PT-MATE/packages/flutter_inappwebview_ohos
cd "$SRC"
copied=0
for pkg in flutter_inappwebview flutter_inappwebview_ohos flutter_inappwebview_android; do
  [ -d "$SRC/$pkg" ] || continue
  [ -d "$DST/$pkg" ] || continue
  while IFS= read -r f; do
    rel=${f#$SRC/}
    case "$rel" in
      */example/*|*/test/*|*/build/*|*/.cxx/*|*/har/*|*/oh_modules/*|*/oh-package-lock.json5) continue ;;
    esac
    mkdir -p "$DST/$(dirname "$rel")"
    cp "$SRC/$rel" "$DST/$rel"
    echo "UPDATED $rel"
    copied=$((copied+1))
  done < <(cd "$SRC" && diff -rq "$SRC/$pkg" "$DST/$pkg" 2>/dev/null | sed -n 's/^Files .* and \(.*\) differ$/\1/p; s/^Only in \(.*\): \(.*\)$/\1\/\2/p')
done
echo "TOTAL_COPIED=$copied"
echo "=== 我们的 pubspec 与上游差异 ==="
diff "$SRC/flutter_inappwebview/pubspec.yaml" "$DST/flutter_inappwebview/pubspec.yaml" | head -20