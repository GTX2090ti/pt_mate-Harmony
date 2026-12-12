cd /d/DSHX/PT-MATE-344-test
unset http_proxy https_proxy all_proxy
export NO_PROXY=127.0.0.1,localhost
FL=/d/HarmonyDev/flutter_flutter_344/bin/flutter.bat
ver() { echo "--- $1 ---"; for p in pointycastle encrypt dart_jsonwebtoken xml webdav_client; do v=$(awk -v pkg="  $p:" 'BEGIN{f=0} $0==pkg{f=1;next} f&&/version:/{print $2; exit}' pubspec.lock); echo "$p=$v"; done; }
ver "当前(带 override)"
cp pubspec.yaml pubspec.yaml.bak; cp pubspec.lock pubspec.lock.bak
sed -i '155s/^  pointycastle: \^4\.0\.0$/  # pointycastle: ^4.0.0/' pubspec.yaml
$FL pub get > /tmp/pgd.txt 2>&1; echo "D exit=$?"
ver "去掉 pointycastle override 后"
cp pubspec.yaml.bak pubspec.yaml; cp pubspec.lock.bak pubspec.lock
rm -f pubspec.yaml.bak pubspec.lock.bak
$FL pub get > /tmp/pgr.txt 2>&1; echo "restore exit=$?"