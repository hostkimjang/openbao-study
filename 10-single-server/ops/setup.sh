#!/bin/sh
# 처음 설치할 때 한 번 실행한다. root 토큰으로 로그인한 ops 셸에서 실행한다.
set -eu

bao secrets enable -path=secret kv-v2
bao kv put secret/app/db username=app password=not-a-real-secret-v1
bao policy write app-read /policies/app-read.hcl
bao auth enable approle
bao write auth/approle/role/app \
    token_policies=app-read \
    token_ttl=15m \
    token_max_ttl=15m \
    secret_id_ttl=10m \
    secret_id_num_uses=1
