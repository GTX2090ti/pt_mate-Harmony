cd /d/DSHX/PT-MATE
files=$(git ls-files | grep -E '^(\.tmp_|\.dsh/|\.cred_probe|\.anidb_card|_a25|_a255|_a258|_analyze|_b25|_b344|_b_ov|_build|_c344|_clone|_copy|_dump|_exp|_fpadd|_fpi|_hdarea|_hdlist|_hdc|_iw|_m25|_mui|_outdated|_rel|_scr|_t25|_t_|_test|_up|_upgrade|_v25|_v344|_dchk|_d258|_img|_fmt|_nw|_prefs|_test253\.hap|log\.properties|ohos/log\.properties)' | head -60)
echo "TO_REMOVE:"; echo "$files" | head -20
echo "$files" | xargs -r git rm --cached -q
git commit -q -m "chore: 清理误提交的临时文件与调试产物" || echo "nothing to commit"
git push origin master 2>&1 | tail -2
echo "HEAD=$(git log -1 --format=%h) FILES=$(git ls-files | grep -cE '^(\.tmp_|\.dsh/|_)' || true)"