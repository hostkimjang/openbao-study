#!/bin/sh
# 기동 준비 때마다 실행한다. Agent 한 번 실행에 쓸 role-id와 래핑된 secret-id를 공급한다.
# 임시 파일에 먼저 받고, 둘 다 성공했을 때만 제자리로 옮긴다. 실패하면 기존 파일을 건드리지 않는다.
set -eu
umask 027

dir=/agent/auth
tmp_role="$dir/.role-id.tmp"
tmp_secret="$dir/.secret-id.tmp"
trap 'rm -f "$tmp_role" "$tmp_secret"' EXIT

bao read -field=role_id auth/approle/role/app/role-id > "$tmp_role"
bao write -wrap-ttl=5m -field=wrapping_token -f auth/approle/role/app/secret-id > "$tmp_secret"

mv "$tmp_role" "$dir/role-id"
mv "$tmp_secret" "$dir/secret-id"
ls -l "$dir"
