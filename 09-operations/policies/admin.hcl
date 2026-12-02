# 실습용 관리자 정책. 모든 경로에 sudo까지 허용하므로 root 토큰에 가까운 권한이다.
# 운영에서는 작업별로 나눈 정책을 쓴다.
path "*" {
  capabilities = ["create", "read", "update", "patch", "delete", "list", "sudo"]
}
