cd /d/DSHX/PT-MATE-344-test
HAP=build/ohos/hap/entry-default-unsigned.hap
ls -l $HAP
sha256sum $HAP
echo "--- module.json ---"
unzip -p $HAP module.json | head -c 800
echo
echo "--- 插件符号 ---"
unzip -p $HAP ets/modules.abc > /tmp/m344.abc
for s in SharedPreferencesOhos SecureStorageOhos FilePickerOhos PackageInfoOhos PathProviderOhos ManualPluginRegistrant InAppWebViewFlutterPlugin; do
  c=$(grep -c "$s" /tmp/m344.abc || true)
  echo "$s=$c"
done