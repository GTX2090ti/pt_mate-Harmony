cd /d/DSHX/PT-MATE-344-test
unset http_proxy https_proxy all_proxy
export NO_PROXY=127.0.0.1,localhost
DEVECO_WIN=$(cygpath -w "/d/DevEco Studio")
FLUTTER_WIN=$(cygpath -w "/d/HarmonyDev/flutter_flutter_344")
export PATH="$DEVECO_WIN\jbr\bin;$DEVECO_WIN\tools\ohpm\bin;$DEVECO_WIN\tools\node;$DEVECO_WIN\tools\hvigor\bin;$FLUTTER_WIN\bin;$PATH"
export DEVECO_SDK_HOME="$DEVECO_WIN\sdk"
export NODE_HOME="$DEVECO_WIN\tools\node"
/d/HarmonyDev/flutter_flutter_344/bin/flutter.bat build hap --release --no-codesign
echo "FLUTTER_EXIT=$?"