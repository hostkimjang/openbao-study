storage "raft" {
  path    = "/openbao/file"
  node_id = "bao-1"
}

# 운영자와 Agent가 쓰는 API
listener "unix" {
  address      = "/run/openbao/api.sock"
  socket_mode  = "0660"
  socket_user  = "100"
  socket_group = "1000"
}

# Raft 클러스터 주소용. 127.0.0.1에만 묶는다(07장).
listener "tcp" {
  address         = "127.0.0.1:8200"
  cluster_address = "127.0.0.1:8201"
  tls_disable     = true
}

api_addr     = "http://127.0.0.1:8200"
cluster_addr = "https://127.0.0.1:8201"

audit "file" "to-file" {
  options = {
    file_path = "/openbao/logs/audit.log"
  }
}
