storage "raft" {
  path    = "/openbao/file"
  node_id = "bao-1"
}

# 운영자와 Agent가 쓰는 API. 소켓 파일 권한을 가진 사용자만 접속한다.
# socket_mode, socket_user, socket_group은 세 값을 모두 지정해야 적용된다.
listener "unix" {
  address      = "/run/openbao/api.sock"
  socket_mode  = "0660"
  socket_user  = "100"
  socket_group = "1000"
}

# Raft에는 클러스터 주소가 필요해서 TCP 리스너를 하나 둔다.
# 127.0.0.1에만 묶어 다른 호스트나 컨테이너에서는 닿지 않게 한다.
listener "tcp" {
  address         = "127.0.0.1:8200"
  cluster_address = "127.0.0.1:8201"
  tls_disable     = true
}

api_addr     = "http://127.0.0.1:8200"
cluster_addr = "https://127.0.0.1:8201"
