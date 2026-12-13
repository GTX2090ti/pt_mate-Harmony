#!/usr/bin/env bash
# 构建鸿蒙 HAP 并自动归档历史版本
#
# 用法：
#   ./scripts/build_hap.sh              # release 构建 + 归档（顶层只留最新版本）
#   ./scripts/build_hap.sh --keep 3    # 顶层额外保留最近 3 个版本
#   ./scripts/build_hap.sh --no-archive # 只构建，不归档
#
# 产物：
#   build/ohos/hap/entry-default-unsigned.hap  →  hap/PTMate-<build>-unsigned.hap
#   并生成同名 .sha256
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

ARCHIVE=1
KEEP=1
for arg in "$@"; do
  case "$arg" in
    --keep) KEEP="${2:-1}"; shift ;;
    --no-archive) ARCHIVE=0 ;;
  esac
done

# ---- 工具链环境 ----
DEVECO="${DEVECO_STUDIO_HOME:-D:/DevEco Studio}"
# 主线工具链：Flutter 3.50.0+ohos-1.4.3（Dart 3.14.0），见 sync/upstream-2.29.9。
# 旧的 3.41.10 / 3.44.9 仍留在 D:/HarmonyDev/flutter_flutter_341、_344，
# 需要回滚时用 FLUTTER_HOME 覆盖。
FLUTTER_ROOT="${FLUTTER_HOME:-D:/HarmonyDev/flutter_flutter_350}"

if [ ! -d "$DEVECO/tools/hvigor/bin" ]; then
  echo "找不到 DevEco Studio 工具链：$DEVECO" >&2
  echo "可用 DEVECO_STUDIO_HOME 环境变量指定实际路径。" >&2
  exit 1
fi

# Windows 侧的 node / hvigor 只认反斜杠路径，Git Bash 的 POSIX 路径会让它们找不到 node
DEVECO_WIN=$(cygpath -w "$DEVECO" 2>/dev/null || echo "$DEVECO")
FLUTTER_WIN=$(cygpath -w "$FLUTTER_ROOT" 2>/dev/null || echo "$FLUTTER_ROOT")
export PATH="$DEVECO_WIN\jbr\bin;$DEVECO_WIN\tools\ohpm\bin;$DEVECO_WIN\tools\node;$DEVECO_WIN\tools\hvigor\bin;$FLUTTER_WIN\bin;$PATH"
export DEVECO_SDK_HOME="$DEVECO_WIN\sdk"
# 官方 hvigorw.js 需要 NODE_HOME 才能定位 node
export NODE_HOME="$DEVECO_WIN\tools\node"
# DevEco 6.x 的 tools/hvigor 目录没有 npm 布局的 node_modules/@ohos/*，
# 而 flutter SDK 自带的 flutter-hvigor-plugin 会 import '@ohos/hvigor' 与
# '@ohos/hvigor-ohos-plugin'：前者从 SDK 目录向上找不到（报
# "Cannot find module '@ohos/hvigor'"/"Cannot find module '@ohos/hvigor-ohos-plugin'"），
# 后者从 DevEco 的 hvigor-ohos-plugin 目录向上也找不到。
# 解决办法：把 DevEco 自带的两份实现以 junction 挂到 Flutter SDK 的
# packages/flutter_tools/hvigor/node_modules/@ohos/ 下，再用 NODE_PATH 指过去
# （不改 DevEco Studio 安装目录，也不需要联网装 npm 包）：
#   powershell -NoProfile -Command "New-Item -ItemType Junction \
#     -Path '<flutter>/packages/flutter_tools/hvigor/node_modules/@ohos/hvigor' \
#     -Target 'D:/DevEco Studio/tools/hvigor/hvigor'"
#   （hvigor-ohos-plugin 同理，target 为 .../tools/hvigor/hvigor-ohos-plugin）
export NODE_PATH="$FLUTTER_WIN\\packages\\flutter_tools\\hvigor\\node_modules${NODE_PATH:+;$NODE_PATH}"

# ---- 构建 ----
# 必须带 --no-codesign：3.44 的 flutter 工具在收产物前会强制检查 ohos 工程的
# signingConfigs，没有配置就报「请通过DevEco Studio打开ohos工程后配置调试签名」
# 并直接退出，产物不会落到 build/ohos/hap/。我们本来就用 HoKit 在构建后单独签名，
# 所以这里跳过 flutter 侧签名，产出 entry-default-unsigned.hap。
echo "==> 构建 HAP (release, 跳过 flutter 侧签名)"
"$FLUTTER_ROOT/bin/flutter.bat" build hap --release --no-codesign

SRC="build/ohos/hap/entry-default-unsigned.hap"
if [ ! -f "$SRC" ]; then
  echo "构建产物缺失：$SRC" >&2
  exit 1
fi

# ---- 取构建号并落到 hap/ ----
BUILD_CODE="$(sed -n 's/^version:[[:space:]]*//p' pubspec.yaml | head -1 | cut -d+ -f2)"
if [ -z "$BUILD_CODE" ]; then
  echo "无法从 pubspec.yaml 解析构建号" >&2
  exit 1
fi

DEST="hap/PTMate-${BUILD_CODE}-unsigned.hap"
mkdir -p hap
cp "$SRC" "$DEST"

# ---- 生成 sha256 ----
# 格式与仓库既有产物一致：<hash><两个空格><文件名>
# 不依赖 python：Windows 的 python 命令可能是 Microsoft Store 占位符。
HASH="$(sha256sum "$DEST" | cut -d" " -f1)"
printf '%s  %s\n' "$HASH" "$(basename "$DEST")" > "$DEST.sha256"

echo "==> 产物: $DEST"
ls -lh "$DEST" "$DEST.sha256"

# ---- 归档历史版本 ----
if [ "$ARCHIVE" -eq 1 ]; then
  echo "==> 归档历史版本"
  bash scripts/archive_hap.sh --keep "$KEEP"
fi

echo "==> 完成"
