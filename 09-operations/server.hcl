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

# 감사 장치. 2.7.2는 API로 감사 장치를 추가할 수 없고 설정 파일로 선언해야 한다.
audit "file" "to-file" {
  options = {
    file_path = "/openbao/logs/audit.log"
  }
}
