#!/system/bin/sh
# taiyi_clean.sh [list|delete]
#   <stem>-<N>.<ext> 形式の重複を対象にする (ext は taiyi / model など)。
#   ・<stem>.<ext> が存在する → その <stem>-<N> 群を削除 (基準名は残す)
#   ・基準名が無く <stem>-<N> が 2 件以上 → 孤児化した重複とみなし全削除
#   ・単独の <stem>-<N>.<ext> は版番号の可能性があるので触らない
MODE=${1:-list}
ROOT=/sdcard/Android/data/com.xiaomi.aiservice/files/download/taiyi
DEL=0

for d in $(find $ROOT -type d 2>/dev/null); do
  ls "$d" 2>/dev/null | grep -qE '\.(taiyi|model)$' || continue
  for f in $(ls "$d" 2>/dev/null | grep -E '\.(taiyi|model)$'); do
    case "$f" in
      *-[0-9]*) ;;
      *) continue ;;
    esac
    ext=${f##*.}
    stem=$(echo "$f" | sed -E 's/-[0-9][0-9]*\.[A-Za-z0-9]+$//')
    cnt=$(ls "$d" 2>/dev/null | grep -c "^$stem-[0-9][0-9]*\.$ext$")
    if [ -f "$d/$stem.$ext" ] || [ "$cnt" -ge 2 ]; then
      sz=$(stat -c %s "$d/$f" 2>/dev/null)
      DEL=$((DEL+1))
      [ "$MODE" = delete ] && rm -f "$d/$f"
      echo "$MODE $d/$f ($sz)"
    fi
  done
done
echo "TOTAL=$DEL"
