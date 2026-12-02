#!/bin/sh
# 08장 실습용 키 파일 도구. seal-key 볼륨의 시험용 키만 다룬다.
# 사용법: keytool.sh new|backup|corrupt|remove|restore|list [키 이름]
set -eu

dir=/openbao/seal
cmd="${1:-list}"
name="${2:-lab-key-1}"

case "$cmd" in
  new)      # 32바이트 난수 키를 새로 만든다
    head -c 32 /dev/urandom > "$dir/$name" ;;
  backup)   # 키를 같은 볼륨에 .backup으로 복사해 둔다(실습용)
    cp "$dir/$name" "$dir/$name.backup" ;;
  corrupt)  # 같은 이름에 다른 난수를 덮어써 틀린 키로 만든다
    head -c 32 /dev/urandom > "$dir/$name" ;;
  remove)   # 키 파일을 지운다
    rm -f "$dir/$name" ;;
  restore)  # .backup으로 원래 키를 되돌린다
    cp "$dir/$name.backup" "$dir/$name" ;;
  list) ;;
  *)
    echo "usage: keytool.sh new|backup|corrupt|remove|restore|list [name]" >&2
    exit 2 ;;
esac

# 서버(openbao, 100:1000)만 읽을 수 있게 한다.
for f in "$dir"/*; do
  [ -e "$f" ] || continue
  chown 100:1000 "$f"
  chmod 0400 "$f"
done
ls -l "$dir"
