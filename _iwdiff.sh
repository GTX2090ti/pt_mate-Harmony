cd /d/DSHX/_inappwebview_102
git log -1 --format='HEAD=%H %ad'
echo "=== 每个子包差异文件数 ==="
for d in flutter_inappwebview flutter_inappwebview_platform_interface flutter_inappwebview_ohos flutter_inappwebview_android flutter_inappwebview_ios flutter_inappwebview_macos flutter_inappwebview_web flutter_inappwebview_windows; do
  if [ -d "/d/DSHX/_inappwebview_102/$d" ] && [ -d "/d/DSHX/PT-MATE/packages/flutter_inappwebview_ohos/$d" ]; then
    n=$(diff -rq "/d/DSHX/_inappwebview_102/$d" "/d/DSHX/PT-MATE/packages/flutter_inappwebview_ohos/$d" 2>/dev/null | wc -l)
    echo "$d: $n"
  fi
done
echo "=== flutter_inappwebview 变化清单 ==="
diff -rq "/d/DSHX/_inappwebview_102/flutter_inappwebview" "/d/DSHX/PT-MATE/packages/flutter_inappwebview_ohos/flutter_inappwebview" 2>/dev/null | head -20
echo "=== flutter_inappwebview_ohos 变化清单 ==="
diff -rq "/d/DSHX/_inappwebview_102/flutter_inappwebview_ohos" "/d/DSHX/PT-MATE/packages/flutter_inappwebview_ohos/flutter_inappwebview_ohos" 2>/dev/null | head -10