cd /d/DSHX/PT-MATE-344-test
unset http_proxy https_proxy all_proxy
export NO_PROXY=127.0.0.1,localhost
FL=/d/HarmonyDev/flutter_flutter_344/bin/flutter.bat
cp pubspec.yaml pubspec.yaml.bak
cp pubspec.lock pubspec.lock.bak

run() {
  echo "=== $1 ==="
  $FL pub get > /tmp/pg.txt 2>&1
  echo "exit=$?"
  grep -Ei "error|because|requires|constraint|sdk" /tmp/pg.txt | head -6
  cp pubspec.yaml.bak pubspec.yaml
  cp pubspec.lock.bak pubspec.lock
}

# A: sdk ^3.13.0
sed -i 's/^  sdk: \^3\.11\.0$/  sdk: ^3.13.0/' pubspec.yaml
grep -n '^  sdk:' pubspec.yaml
run "A) sdk: ^3.13.0"

# B: clock ^1.1.3
sed -i 's/^  clock: \^1\.1\.2$/  clock: ^1.1.3/' pubspec.yaml
grep -n 'clock:' pubspec.yaml | head -2
run "B) clock: ^1.1.3"

# C: 去掉 xml override
sed -i 's/^  xml: \^7\.0\.1$/  # xml: ^7.0.1/' pubspec.yaml
grep -n 'xml:' pubspec.yaml | head -3
run "C) 去掉 xml override"

# D: 去掉 pointycastle override
sed -i 's/^  pointycastle: \^4\.0\.0$/  # pointycastle: ^4.0.0/' pubspec.yaml
grep -n 'pointycastle:' pubspec.yaml | head -3
run "D) 去掉 pointycastle override"

cp pubspec.yaml.bak pubspec.yaml
cp pubspec.lock.bak pubspec.lock
rm -f pubspec.yaml.bak pubspec.lock.bak
echo "=== 已还原 ==="
grep -n 'sdk:\|clock:' pubspec.yaml | head -3