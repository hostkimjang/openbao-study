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

# 교체를 마친 뒤. 새 키만 남긴다.
seal "static" {
  current_key_id = "lab-key-2"
  current_key    = "file:///openbao/seal/lab-key-2"
}
