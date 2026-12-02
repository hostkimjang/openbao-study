# Agent가 접속할 OpenBao 주소
vault {
  address = "http://bao:8200"
}

auto_auth {
  method "approle" {
    mount_path = "auth/approle"
    # 인증 실패 뒤 재시도 간격의 상한. 실습에서 빨리 회복하도록 짧게 둔다.
    max_backoff = "5s"
    config = {
      role_id_file_path   = "/agent/auth/role-id"
      secret_id_file_path = "/agent/auth/secret-id"
      # secret-id 파일에는 응답 래핑 토큰이 들어 있다. 이 경로에서 만든 래핑만 받는다.
      secret_id_response_wrapping_path = "auth/approle/role/app/secret-id"
      # 읽은 뒤 secret-id 파일을 지운다.
      remove_secret_id_file_after_reading = true
    }
  }

  # 받은 토큰을 기록할 위치. 메모리(tmpfs)에 두고 소유자만 읽게 한다.
  sink "file" {
    config = {
      path = "/agent/token/token"
      mode = 0600
    }
  }
}

template_config {
  # KV 같은 정적 비밀값을 다시 조회하는 주기. 변화를 빨리 보려고 짧게 둔다.
  static_secret_render_interval = "10s"
  # 템플릿 조회가 재시도 끝에 실패하면 Agent를 종료한다.
  exit_on_retry_failure = true
}

template {
  source               = "/agent/config/db.json.ctmpl"
  destination          = "/secrets/db.json"
  perms                = "0640"
  error_on_missing_key = true
}
