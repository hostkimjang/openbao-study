#!/bin/sh
# 기동 준비 단계에서 Agent를 한 번 실행한다.
# 60초 안에 렌더링을 마치지 못하면 실패로 끝내고, Agent가 받은 토큰은 성공·실패와 관계없이 회수한다.
set -u

timeout 60 bao agent -config=/agent/config/agent.hcl -exit-after-auth
rc=$?
echo "run-once: agent exited with code $rc"

if [ -s /agent/token/token ]; then
  if BAO_TOKEN="$(cat /agent/token/token)" bao token revoke -self >/dev/null; then
    echo "run-once: agent token revoked"
  else
    echo "run-once: failed to revoke agent token" >&2
    rc=1
  fi
  rm -f /agent/token/token
fi

if [ "$rc" -eq 0 ] && [ ! -s /secrets/db.json ]; then
  echo "run-once: /secrets/db.json was not rendered" >&2
  rc=1
fi

exit "$rc"
