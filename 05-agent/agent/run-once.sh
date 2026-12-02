#!/bin/sh
# Agent를 한 번만 실행해 템플릿을 렌더링하고, Agent가 받은 토큰을 스스로 회수한다.
# --no-revoke를 주면 회수 단계를 건너뛴다(9절에서 차이를 보는 용도).
set -u

revoke=yes
if [ "${1:-}" = "--no-revoke" ]; then
  revoke=no
fi

bao agent -config=/agent/config/agent.hcl -exit-after-auth
rc=$?
echo "run-once: agent exited with code $rc"

if [ -s /agent/token/token ]; then
  if [ "$revoke" = yes ]; then
    if BAO_TOKEN="$(cat /agent/token/token)" bao token revoke -self >/dev/null; then
      echo "run-once: agent token revoked"
    else
      echo "run-once: failed to revoke agent token" >&2
      rc=1
    fi
  else
    echo "run-once: token left valid (--no-revoke)"
  fi
  rm -f /agent/token/token
fi

exit "$rc"
