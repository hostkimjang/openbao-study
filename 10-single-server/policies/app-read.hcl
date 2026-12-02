# app 아래 KV v2 값만 읽는다. 자기 토큰 회수는 default 정책이 허용한다.
path "secret/data/app/*" {
  capabilities = ["read"]
}
