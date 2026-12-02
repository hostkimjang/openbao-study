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

# root key를 이 키로 감싸 저장하고, 시작할 때 자동으로 푼다.
# 키 파일은 32바이트 원시값이나 줄바꿈 없는 hex·base64 문자열이어야 한다.
seal "static" {
  current_key_id = "lab-key-1"
  current_key    = "file:///openbao/seal/lab-key-1"
}
