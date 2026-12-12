SRC=/d/DSHX/_inappwebview_102
DST=/d/DSHX/PT-MATE/packages/flutter_inappwebview_ohos
copied=0
for pkg in flutter_inappwebview flutter_inappwebview_ohos flutter_inappwebview_android; do
  [ -d "$SRC/$pkg" ] || continue
  diff -rq "$SRC/$pkg" "$DST/$pkg" 2>/dev/null | while IFS= read -r line; do
    case "$line" in
      Files\ *)
        x=${line#Files }; x=${x%% and *}
        rel=${x#"$SRC"/}
        case "$rel" in */example/*|*/test/*|*/build/*|*/.cxx/*|*/har/*|*/oh_modules/*|*/oh-package-lock.json5) continue ;; esac
        mkdir -p "$DST/$(dirname "$rel")"; cp "$x" "$DST/$rel"; echo "UPDATED $rel" ;;
      Only\ in\ *)
        dir=${line#Only in }; dir=${dir%%: *}; name=${line##*: }
        rel=${dir#"$SRC"/}/$name
        case "$rel" in */example/*|*/test/*|*/build/*|*/.cxx/*|*/har/*|*/oh_modules/*|*/oh-package-lock.json5) continue ;; esac
        mkdir -p "$DST/$(dirname "$rel")"; cp -r "$dir/$name" "$DST/$rel"; echo "ADDED $rel" ;;
    esac
  done
done
echo "=== 复制后剩余差异（排除构建产物） ==="
diff -rq "$SRC/flutter_inappwebview_ohos" "$DST/flutter_inappwebview_ohos" 2>/dev/null | grep -v -E '\.cxx|/build|/har|oh_modules|oh-package-lock' | head -10