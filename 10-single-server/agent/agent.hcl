# 같은 호스트의 Unix 소켓으로 접속한다.
vault {
  address = "unix:///run/openbao/api.sock"
}

auto_auth {
  method "approle" {
    mount_path = "auth/approle"
    # 한 번만 실행하는 Agent라 인증에 실패하면 재시도하지 않고 끝낸다.
    exit_on_err = true
    config = {
      role_id_file_path                   = "/agent/auth/role-id"
      secret_id_file_path                 = "/agent/auth/secret-id"
      secret_id_response_wrapping_path    = "auth/approle/role/app/secret-id"
      remove_secret_id_file_after_reading = true
    }
  }

  sink "file" {
    config = {
      path = "/agent/token/token"
      mode = 0600
    }
  }
}

template_config {
  exit_on_retry_failure = true
}

template {
  source               = "/agent/config/db.json.ctmpl"
  destination          = "/secrets/db.json"
  perms                = "0640"
  error_on_missing_key = true
}
