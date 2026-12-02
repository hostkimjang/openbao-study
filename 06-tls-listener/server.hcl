storage "raft" {
  path    = "/openbao/file"
  node_id = "bao-1"
}

# TLS로 API를 연다. 인증서와 개인키는 certgen이 tls 볼륨에 만든다.
listener "tcp" {
  address       = "0.0.0.0:8200"
  tls_cert_file = "/tls/server.pem"
  tls_key_file  = "/tls/server.key"
}

api_addr     = "https://bao:8200"
cluster_addr = "https://bao:8201"
