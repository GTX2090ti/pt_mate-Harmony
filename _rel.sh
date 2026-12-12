cd /d/DSHX/PT-MATE
git add -A
git reset -q -- ohos/hvigorw.bat 2>/dev/null || true
for p in _*.txt _*.jpeg _*.sh _*.diff _*.bin _*.html _test253.hap .tmp_* .dsh* log.properties ohos/log.properties; do
  git reset -q -- $p 2>/dev/null || true
done
echo "staged=$(git diff --cached --name-only | wc -l)  merge_head=$(git rev-parse -q --verify MERGE_HEAD >/dev/null && echo yes || echo no)"
git -c core.editor=true commit -q -m "release: ohos-v1.2.13 (2.29.9+258)" -m "全量同步上游 2.29.9（图片磁盘缓存、Dio 超时统一、逐站保存刷新结果、WebDAV 修复）；切 Flutter 3.50.0+ohos-1.4.3（Dart 3.14.0）；新增 hdarea 站点配置并通用化封面能力；修复 hdarea 大小显示 0.00 GB 与种子详情「其他版本」多余行；flutter_inappwebview 升级到 6.1.5-ohos-1.0.2。" || echo "COMMIT_FAILED"
git log --oneline -1
git checkout master 2>&1 | tail -2
git merge --no-ff sync/upstream-2.29.9 -m "merge: sync/upstream-2.29.9 合并回 master（ohos-v1.2.13）" 2>&1 | tail -3
git log --oneline -1
git push origin master 2>&1 | tail -3
git push origin sync/upstream-2.29.9 2>&1 | tail -2
git tag -a ohos-v1.2.13 -m "ohos-v1.2.13 (2.29.9+258)" 2>/dev/null || echo "tag exists"
git push origin ohos-v1.2.13 2>&1 | tail -2
echo "FINAL=$(git log -1 --format=%h) BRANCH=$(git rev-parse --abbrev-ref HEAD)"