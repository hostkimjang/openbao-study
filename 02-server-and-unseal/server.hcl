# 단일 노드 Raft 저장소. 모든 데이터는 암호화된 상태로 이 경로에 저장된다.
storage "raft" {
  path    = "/openbao/file"
  node_id = "bao-1"
}

# 실습용으로 TLS 없이 연다. 포트를 호스트에 공개하지 않으므로 같은 Compose 네트워크 안에서만 접속할 수 있다.
listener "tcp" {
  address     = "0.0.0.0:8200"
  tls_disable = true
}

# 클라이언트와 다른 노드에 알리는 주소. Raft를 쓰면 cluster_addr이 필요하다.
api_addr     = "http://bao:8200"
cluster_addr = "https://bao:8201"
