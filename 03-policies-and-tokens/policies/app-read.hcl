# app 아래 KV v2 값만 읽는다. KV v2의 값 경로에는 data/가 붙는다.
path "secret/data/app/*" {
  capabilities = ["read"]
}
