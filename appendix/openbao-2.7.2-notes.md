# OpenBao 2.7.2에서 확인한 동작

이 부록은 `openbao/openbao:2.7.2` 이미지와 고정 커밋 `9e0a0d3c3504a0a00b45e61355afac5e35c78379`에서 주의할 동작을 찾는 참고 자료다. 목표는 이전 Vault 예제를 따라 하다가 생기는 차이와, 같은 오류라도 실행 환경에 따라 달라지는 부분을 구별하는 것이다. 별도 순차 실습이 아니므로 해당 항목의 장 링크로 돌아가 실행 위치와 선행 상태를 함께 읽는다.

기존 실행 환경 기록은 **2026-11-09, Windows Docker Desktop의 Linux Engine 29.8.2, Compose v5.6.0**이다. 실행 관찰과 소스 조건을 섞지 않도록 마지막 열에 근거의 성격을 적었다. `장 정리`는 원문에 정리된 환경 정보이고, `실습 기록`은 본문에 남은 관찰·출력이며, `소스`는 연결한 고정 커밋에서 확인하는 조건이다. 원문에서 확인 방식을 더 세분하지 않은 항목은 새 실행 증거가 있는 것처럼 분류하지 않았다. 이번 재검증 범위와 진행 상태는 [검증 기록](../docs/verification.md)에 모은다.

이 표는 다른 버전의 지원 목록이 아니다. 공식 웹 문서는 2.7.x 설명이므로 고정 이미지의 모든 장애 조건을 대신 검증하지 않는다. 오류를 해결하려면 [문제 해결](troubleshooting.md), 용어가 낯설면 [용어 정리](glossary.md)를 함께 본다.

## 1. 서버와 리스너

| 동작 | 확인한 결과와 해석 | 근거·관련 실습 |
| --- | --- | --- |
| 이미지의 실행 사용자와 기본 명령 | `openbao`(UID 100, GID 1000). 기본 진입 경로에서 별도 명령이 없으면 `server -dev`로 뜬다 | 장 정리: [00장](../00-setup/README.md) |
| 설정 파일 위치 | 기본 진입 스크립트가 `bao server -config=/openbao/config`로 실행한다. 디렉터리의 `.hcl`·`.json` 설정 파일을 읽는다 | 장 정리: [02장](../02-server-and-unseal/README.md), [공식 설정 문서](https://openbao.org/docs/configuration/) |
| `bao status` 종료 코드 | 해제 상태 0, 봉인 상태 2, 접속 오류 1. HTTP 응답 코드가 아닌 CLI 프로세스의 종료 코드다 | 실습 기록: [02장](../02-server-and-unseal/README.md) |
| Unix 소켓 권한 | `socket_mode`, `socket_user`, `socket_group`을 모두 적어야 권한 설정이 적용된다. 하나라도 빠지면 오류 없이 설정을 건너뛴다. 이 이미지 실습에서는 `srwxr-xr-x`로 생성됐다 | 실습 기록·소스: [07장 2절](../07-unix-socket/README.md#2-272에서-확인한-두-가지-주의점) |
| Raft와 리스너 | Unix 리스너만 두면 해제가 `cluster addresses not found`(HTTP 500)로 실패했다. `disable_clustering = true`는 Raft와 함께 쓸 수 없다. 실습에서는 TCP 클러스터 리스너를 추가했다 | 실습 기록: [07장](../07-unix-socket/README.md) |

`entrypoint`를 `sleep`이나 별도 스크립트로 바꾼 `client`, `ops`, `agent` 서비스는 이미지의 기본 서버 명령을 그대로 실행하지 않는다. 같은 이미지라도 어떤 프로세스를 시작하는지 Compose에서 먼저 확인한다.

설정 디렉터리의 ‘파일을 읽는다’는 설명에는 확장자 조건이 있다. `.txt` 메모와 달리 `backup.hcl`도 설정 파일로 읽힐 수 있으므로 이전 설정을 같은 폴더에 확장자 그대로 보관하지 않는다. 이는 [공식 설정 문서](https://openbao.org/docs/configuration/)의 디렉터리 로딩 규칙을 반영한 설명이며 별도 재현 결과는 아니다.

소켓의 구체적인 기본 모드는 실행 환경의 umask에도 영향을 받는다. 세 설정을 모두 요구하는 조건과 `srwxr-xr-x`라는 관찰값을 구별한다. Raft를 위해 둔 loopback TCP 리스너에서도 API가 응답하므로 ‘소켓만으로 모든 접근을 제한했다’고 판단하지 않는다.

소켓 설정 조건의 근거: [listener_unix.go](https://github.com/openbao/openbao/blob/9e0a0d3c3504a0a00b45e61355afac5e35c78379/internal/command/server/listener_unix.go#L21-L30). 이 소스 링크가 Raft 오류 실행까지 입증하는 것은 아니며 그 출력은 07장 기록을 본다.

## 2. 감사, 키, root 토큰

| 동작 | 확인한 결과와 해석 | 근거·관련 실습 |
| --- | --- | --- |
| 감사 장치 추가 | 이 실습 설정에서 API 추가는 `cannot enable audit device via API; use declarative, config-based audit device management instead`로 거부됐다. `audit` 블록으로 선언한다 | 실습 기록: [09장 3절](../09-operations/README.md#3-감사-로그) |
| 해제 키 재발급 명령 | `bao operator rekey`는 deprecated 경고를 내며 이 자료에서는 `bao operator rotate-keys`를 쓴다. 2.7.2에서 처음 도입됐다는 뜻은 아니다 | 실습 기록: [09장](../09-operations/README.md), [공식 명령 문서](https://openbao.org/docs/commands/operator/rotate-keys/) |
| 데이터 키 교체 | `bao operator rotate`가 keyring에 새 term을 추가한다. 이전 데이터는 계속 읽혔다. 해제 키 조각 교체와 다른 작업이다 | 실습 기록: [09장 5절](../09-operations/README.md#5-데이터-키-교체) |
| 인증 없는 root 재발급·rekey | `sys/generate-root/*`, `sys/rekey/*`는 각각의 차단 플래그 기본값이 true다. true는 허용이 아닌 차단을 뜻한다 | 소스: 아래 기본값 링크, [09장 8절](../09-operations/README.md#8-root-토큰이-다시-필요할-때) |
| CLI의 root 재발급 | `bao operator generate-root`는 인증이 필요한 `sys/generate-root-token/*`을 쓴다. 관리자 토큰과 현재 해제 키 정족수로 진행했고, 권한 있는 토큰이 없을 때는 HTTP `403 permission denied`로 시작하지 못했다 | 실습 기록·소스: [09장 8절](../09-operations/README.md#8-root-토큰이-다시-필요할-때) |

인증 없는 root 생성 경로는 `disable_unauthed_generate_root_endpoints`, 인증 없는 rekey 경로는 `disable_unauthed_rekey_endpoints`가 각각 제어한다. 현재 CLI의 인증 경로와 과거 인증 없는 API를 같은 것으로 읽지 않는다. 관리자 로그인을 먼저 검증하고 root를 폐기하는 순서는 이 차이 때문에 필요하다.

root API 근거: [리스너의 두 차단 플래그 기본값](https://github.com/openbao/openbao/blob/9e0a0d3c3504a0a00b45e61355afac5e35c78379/internal/helper/configutil/listener.go#L172-L189), [CLI의 생성 API 경로](https://github.com/openbao/openbao/blob/9e0a0d3c3504a0a00b45e61355afac5e35c78379/api/sys_generate_root.go#L19-L23).

감사 대상에도 한계가 있다. `sys/init`, `sys/seal-status`, `sys/seal`, `sys/unseal`, `sys/leader`, `sys/health`, Raft의 bootstrap·join 등 일부 시스템 경로는 감사에서 제외된다. 민감한 문자열의 기본 HMAC 처리도 모든 자료형·필드의 평문 부재를 보장하지 않는다. 제외 경로와 검색 결과의 해석은 [09장 감사 로그](../09-operations/README.md#3-감사-로그), 규칙은 [공식 감사 문서](https://openbao.org/docs/audit/)를 본다.

선언형 장치의 추가·제거 반영은 [공식 설정 문서](https://openbao.org/docs/configuration/audit/)가 재시작과 `SIGHUP`을 설명한다. 본문의 실습 경로와 `SIGHUP`·기존 장치 옵션 변경의 추가 시험을 구분한다.

## 3. static seal

| 동작 | 확인한 결과와 해석 | 근거·관련 실습 |
| --- | --- | --- |
| 키 파일 형식 | 32바이트 원시값, 줄바꿈 없는 64자 hex를 받았다. 끝에 줄바꿈이 붙은 base64는 `unknown encoding for AES-256 key`로 시작하지 못했다 | 실습 기록: [08장](../08-static-seal/README.md) |
| 키 파일이 없을 때 | `Error configuring seal "static"`으로 서버가 종료했다. 전체 오류에서 부재와 권한 문제를 구별한다 | 실습 기록: [08장](../08-static-seal/README.md), [문제 해결](troubleshooting.md#3-static-seal) |
| 키가 틀렸을 때 | 서버는 실행 중이지만 봉인 상태로 `message authentication failed`를 반복해 남겼다 | 실습 기록: [08장](../08-static-seal/README.md) |
| 복구 키 | 수동 봉인 뒤 다시 열기를 승인했다. 잘못된 static 키 상태에서는 `failed to verify recovery key`로 실패했고 저장소를 열지 못했다 | 실습 기록: [08장](../08-static-seal/README.md) |
| 키 교체 | `previous_key`를 함께 두고 기동하면 `upgrading stored keys`로 새 키에 다시 감쌌다. 그 뒤 이전 키만으로는 열리지 않았다 | 실습 기록: [08장](../08-static-seal/README.md) |

형식 오류를 고칠 때는 **같은 키 내용의 인코딩**을 바로잡는다. 새 난수를 만들어 원본 키를 덮어쓰는 작업과 다르다. `current_key_id`라는 이름만 맞아도 복구되는 것은 아니며, 그 ID에 대응하는 올바른 키 내용과 파일 경로가 필요하다.

## 4. Agent

| 동작 | 확인한 결과와 해석 | 근거·관련 실습 |
| --- | --- | --- |
| `-exit-after-auth` | 로그인·sink 기록 뒤 설정된 템플릿 렌더링 완료를 기다렸다가 종료한다. Agent 종료 자체는 받은 토큰을 회수하지 않으므로 남은 유효기간 동안 토큰이 유효할 수 있다 | 실습 기록·소스: [05장](../05-agent/README.md), 아래 `agent.go` |
| secret-id를 다 쓴 뒤 재시작 | 계속 실행하는 05장 Agent는 `no known secret ID`로 재시도했다. 이전 파일이 남아 있으면 파일 크기만 보는 healthcheck는 healthy일 수 있다 | 실습 기록: [05장](../05-agent/README.md) |
| `exit_on_err = true` | 10장의 자동 인증 오류에서는 재시도하지 않고 프로세스 종료 코드 1로 끝났다. 템플릿 재시도 설정과는 별개다 | 실습 기록·구성: [10장](../10-single-server/README.md) |
| 버전 고정 | 템플릿의 `secret "secret/data/app/db?version=1"`은 최신 대신 해당 비밀의 버전 1을 요청한다 | 실습 기록: [05장](../05-agent/README.md) |
| 10장 래퍼의 회수 | Agent 본체 종료 뒤 sink 파일이 있으면 자기 토큰 회수를 요청한다. 회수 실패는 최종 실행 실패로 전파하고 sink 파일은 지운다 | 구성 읽기: [run-once.sh](../10-single-server/agent/run-once.sh), [10장 2절](../10-single-server/README.md#2-기동-절차) |
| 60초 제한 | `timeout 60`은 Agent 본체 명령에만 적용한다. 뒤의 회수 API까지 합친 전체 스크립트의 완료 상한이 아니다 | 구성 읽기: [10장 2절](../10-single-server/README.md#2-기동-절차) |

근거: [agent.go](https://github.com/openbao/openbao/blob/9e0a0d3c3504a0a00b45e61355afac5e35c78379/internal/command/agent.go#L718-L734)

Agent 인증 성공, 템플릿 렌더링 성공, 래퍼의 최종 종료 코드, Docker healthcheck는 서로 다른 판정이다. Docker의 `healthy`나 비어 있지 않은 파일 하나로 이번 실행의 인증·최신 파일 생성까지 확인했다고 판단하지 않는다. 토큰 회수도 요청 성공 로그와 최종 종료 코드를 함께 본다. 서버 접속 불가·강제 종료에서의 토큰 잔존과 전체 시간 상한은 별도 장애 시험 대상이다.

## 5. OpenBao 밖의 실행 환경

| 동작 | 확인한 결과와 해석 | 근거·관련 실습 |
| --- | --- | --- |
| Docker 공유 tmpfs 볼륨 | 실습의 `driver_opts` 구성에서는 마지막 사용자의 실행·마운트가 끝나면 내용이 비워졌다. 볼륨 객체나 멈춘 컨테이너가 남는 것과 내용 보존은 별개다 | 실습 기록: [05장](../05-agent/README.md), [10장](../10-single-server/README.md) |
| setgid tmpfs 디렉터리 | `mode=2750`으로 만든 디렉터리에서 새 파일이 디렉터리의 그룹을 물려받았다. `2`가 setgid 비트다 | 실습 기록·구성: [10장](../10-single-server/README.md) |
| PowerShell 인수 처리 | 기존 환경에서 `-config=/agent/config/agent.hcl`처럼 `-`로 시작하고 `=`와 `.`이 든 인수가 `.hcl` 앞에서 나뉘어 전달됐다 | 기존 환경 관찰: [00장](../00-setup/README.md), [05장](../05-agent/README.md) |
| PID 1의 sleep | 검증한 이미지에서 `sleep`을 PID 1로 둔 구성은 종료가 10초 늦어졌고 `init: true`로 완화했다. 모든 sleep 구현의 고정 법칙은 아니다 | 기존 환경 관찰: [05장](../05-agent/README.md) |
| 10장의 재부팅 모의 훈련 | `down`/`up`으로 tmpfs와 컨테이너 안 CLI 로그인 파일은 사라지고 디스크 볼륨은 남았다. 실제 호스트 재부팅·자동 기동 순서는 시험하지 않았다 | 실습 기록·구성: [10장 8절](../10-single-server/README.md#8-시나리오-4-서버-재부팅) |

공유 tmpfs 볼륨의 수명 설명을 Docker의 컨테이너 전용 `tmpfs:`에 그대로 대입하지 않는다. 또한 [공식 tmpfs 문서](https://docs.docker.com/engine/storage/tmpfs/)는 메모리 내용이 swap에 기록될 수 있음을 안내한다. 호스트 swap·메모리 덤프 설정은 기존 기록에서 확인하지 않았다.

PowerShell의 구체적인 버전과 네이티브 인수 전달 모드는 원문에 세부 기록이 없다. 같은 오류가 나면 컨테이너 셸 실행과 비교하고 실제 옵션 순서도 확인한다. 모든 PowerShell 환경에서 항상 분할된다고 단정하지 않는다.
