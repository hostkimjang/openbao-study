# app 아래 KV v2 값만 읽는다.
path "secret/data/app/*" {
  capabilities = ["read"]
}
