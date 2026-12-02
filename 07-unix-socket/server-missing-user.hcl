# 7절 실험용. socket_user를 빼면 나머지 소켓 권한 설정도 적용되지 않는다.
storage "raft" {
  path    = "/openbao/file"
  node_id = "bao-1"
}

listener "unix" {
  address      = "/run/openbao/api.sock"
  socket_mode  = "0660"
  socket_group = "1000"
}

listener "tcp" {
  address         = "127.0.0.1:8200"
  cluster_address = "127.0.0.1:8201"
  tls_disable     = true
}

api_addr     = "http://127.0.0.1:8200"
cluster_addr = "https://127.0.0.1:8201"
