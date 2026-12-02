storage "raft" {
  path    = "/openbao/file"
  node_id = "bao-1"
}

listener "tcp" {
  address     = "0.0.0.0:8200"
  tls_disable = true
}

api_addr     = "http://bao:8200"
cluster_addr = "https://bao:8201"

# 키 교체 중. 이전 키로 저장된 값을 풀고 새 키로 다시 감싼다.
seal "static" {
  current_key_id  = "lab-key-2"
  current_key     = "file:///openbao/seal/lab-key-2"
  previous_key_id = "lab-key-1"
  previous_key    = "file:///openbao/seal/lab-key-1"
}
