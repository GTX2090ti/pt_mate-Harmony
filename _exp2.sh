cd /d/DSHX/PT-MATE-344-test
unset http_proxy https_proxy all_proxy
export NO_PROXY=127.0.0.1,localhost
FL=/d/HarmonyDev/flutter_flutter_344/bin/flutter.bat
cp pubspec.yaml pubspec.yaml.bak
cp pubspec.lock pubspec.lock.bak
show() { grep -A1 -E "^  (xml|pointycastle|encrypt|dart_jsonwebtoken|webdav_client):" pubspec.lock | grep -E "^  [a-z]|version:" | paste - - | head -8; }

# C: 只注释 dependency_overrides 里的 xml（第 152 行）
sed -i '152s/^  xml: \^7\.0\.1$/  # xml: ^7.0.1/' pubspec.yaml
sed -n '80,84p;150,154p' pubspec.yaml
$FL pub get > /tmp/pgc.txt 2>&1; echo "C exit=$?"
grep -Ei "error|because|requires" /tmp/pgc.txt | head -5
echo "--- C 解析结果 ---"; show
cp pubspec.yaml.bak pubspec.yaml; cp pubspec.lock.bak pubspec.lock

# D: 只注释 pointycastle override
sed -i '155s/^  pointycastle: \^4\.0\.0$/  # pointycastle: ^4.0.0/' pubspec.yaml
$FL pub get > /tmp/pgd.txt 2>&1; echo "D exit=$?"
grep -Ei "error|because|requires" /tmp/pgd.txt | head -5
echo "--- D 解析结果 ---"; show
cp pubspec.yaml.bak pubspec.yaml; cp pubspec.lock.bak pubspec.lock
rm -f pubspec.yaml.bak pubspec.lock.bak
echo "=== 还原完成 ==="