# 용어 정리

이 스터디에서 쓰는 용어를 모았다. 목표는 비슷한 이름을 구별하고, 명령·설정·로그에서 본 단어를 실제 실습으로 연결하는 것이다. 순서대로 수행하는 별도 실습은 아니므로 필요한 항목을 찾아 읽는다. 영어 표기와 `role-id`·`role_id` 같은 철자 차이는 공식 문서나 파일에서 검색할 때 사용한다. 마지막 열의 장 링크를 열면 해당 개념을 쓰는 문맥으로 돌아갈 수 있다.

이름이 비슷해도 쓰임은 다르다. **root key는 저장 암호화용 내부 키, root 토큰은 API 인증 수단**이다. 또한 OpenBao의 API 마운트와 Docker의 볼륨 마운트, OpenBao 초기화 `init`과 Compose의 `init: true`를 구별한다.

## 1. 저장과 봉인

| 용어 | 뜻 | 관련 실습 |
| --- | --- | --- |
| 봉인(seal, sealed) | root key를 메모리에서 사용할 수 없어 암호화된 저장소를 열지 못하는 상태. 프로세스가 실행 중이어도 봉인될 수 있다 | [02장](../02-server-and-unseal/README.md) |
| 봉인 해제(unseal, unsealed) | 해제 키나 자동 해제 장치로 root key를 사용할 수 있게 하는 작업. API 로그인과는 별개다 | [02장](../02-server-and-unseal/README.md) |
| 초기화(init) | 저장소를 처음 쓸 때 키 체계와 초기 root 토큰을 만드는 작업. 저장소마다 한 번 하며 재시작할 때 반복하지 않는다 | [02장](../02-server-and-unseal/README.md) |
| 해제 키(unseal key) | Shamir 방식에서 root key를 감싸는 키의 조각. CLI 로그인 토큰을 대신하지 않는다 | [02장](../02-server-and-unseal/README.md) |
| Shamir 분할 | 키를 N개 조각으로 나눠 서로 다른 T개가 모여야 복원되게 하는 방식. N은 shares, T는 threshold다 | [02장](../02-server-and-unseal/README.md) |
| 정족수(threshold, quorum) | 승인이나 봉인 해제에 필요한 서로 다른 키 조각 수. 같은 조각을 반복 입력해 채울 수 없다 | [02장](../02-server-and-unseal/README.md), [09장](../09-operations/README.md) |
| root key | 데이터 키 묶음인 keyring을 감싸는 내부 키. 모든 API 권한을 가진 root 토큰과 다르다 | [02장](../02-server-and-unseal/README.md) |
| keyring | 현재·이전 데이터 키를 보관하는 묶음. 키를 교체해도 이전 데이터를 읽는 데 필요한 키는 남는다 | [09장](../09-operations/README.md) |
| 데이터 키 | 실제 저장 데이터를 암호화하는 개별 키. `bao operator rotate`로 새 세대를 추가한다 | [09장](../09-operations/README.md) |
| term | 데이터 키의 세대 번호. `key-status`의 `Key Term`에서 확인한다 | [09장](../09-operations/README.md) |
| 자동 해제(auto-unseal) | 사람의 Shamir 조각 입력 대신 외부 장치·서비스나 키 파일을 사용하는 해제 방식 | [08장](../08-static-seal/README.md) |
| static seal | 설정 파일이 가리키는 외부 AES-256 키로 자동 해제하는 방식. 그 키 파일의 보관·공급은 별도 책임이다 | [08장](../08-static-seal/README.md) |
| 복구 키(recovery key) | 자동 해제를 쓸 때 초기화에서 받는 조각. 중요 작업을 승인하지만 외부 seal 키를 대신해 저장소를 풀지는 못한다 | [08장](../08-static-seal/README.md) |
| Raft 저장소 | 여러 OpenBao 노드가 저장 상태를 합의할 수 있는 내장 저장 방식. 이 스터디는 단일 노드라 다중 노드 장애 대응을 실험하지 않는다 | [02장](../02-server-and-unseal/README.md) |
| 스냅샷(snapshot) | Raft 저장소 전체 상태를 담은 백업 파일. 별도 감사 로그 볼륨·HCL·외부 키 파일까지 포함하는 백업은 아니다 | [09장](../09-operations/README.md) |
| nonce, Nonce | 진행 중인 키 교체·root 생성 작업을 구별하는 식별자. 같은 작업에 조각을 제출할 때 함께 보낸다 | [09장](../09-operations/README.md) |
| OTP | root 생성 결과를 가리고 마지막 `Encoded Token`을 해석할 때 쓰는 작업용 값. 휴대전화 인증번호와 구별한다 | [09장](../09-operations/README.md) |

## 2. 인증과 권한

| 용어 | 뜻 | 관련 실습 |
| --- | --- | --- |
| OpenBao 마운트(mount) | 비밀 엔진이나 인증 방식을 API 경로에 등록하는 일. 파일 시스템을 연결하는 Docker 볼륨 마운트와 다르다 | [01장](../01-dev-server/README.md), [04장](../04-approle/README.md) |
| KV v2 | 값의 버전을 보관하는 key-value 비밀 엔진. 실제 값 조회 API에는 `data/`, 버전 관리 API에는 `metadata/` 경로를 쓴다 | [01장](../01-dev-server/README.md) |
| 토큰(token) | API 요청마다 보내는 인증 수단. 정책과 수명 등의 조건이 붙는다. 로컬 토큰 파일을 지우는 것과 서버에서 토큰을 회수하는 것은 다르다 | [03장](../03-policies-and-tokens/README.md) |
| root 토큰 | 모든 API 권한을 가진 토큰. 이 실습의 초기 root 토큰에는 만료가 없다. 별도 관리자 로그인을 검증한 뒤 폐기한다. 봉인 해제용 root key는 아니다 | [02장](../02-server-and-unseal/README.md), [09장](../09-operations/README.md) |
| 정책(policy) | API 경로별로 허용할 동작의 목록. 허용하지 않은 요청은 거부한다 | [03장](../03-policies-and-tokens/README.md) |
| capabilities | 정책에서 `read`, `update`, `list`처럼 허용할 동작을 나타내는 이름 | [03장](../03-policies-and-tokens/README.md) |
| `sudo` capability | 특별한 관리자 권한을 요구하는 OpenBao API 사용을 허용한다. Linux의 사용자 전환 명령과 다르다 | [09장](../09-operations/README.md) |
| `default` 정책 | 일반 토큰에 보통 자동 부착되는 정책. 자기 토큰 조회·갱신·회수를 허용하며 발급 설정으로 부착을 제외할 수 있다 | [03장](../03-policies-and-tokens/README.md), [10장](../10-single-server/README.md) |
| TTL | Time To Live. 대상이 유효한 기간 또는 조회 시 남은 수명. 토큰·secret-id·래핑 토큰 중 어느 대상인지 함께 읽는다 | [03장](../03-policies-and-tokens/README.md), [04장](../04-approle/README.md) |
| 최대 TTL(max TTL) | 일반 토큰을 갱신해도 넘을 수 없는 수명 상한. 주기적으로 갱신할 수 있다는 말만으로 무기한 유효하다고 판단하지 않는다 | [03장](../03-policies-and-tokens/README.md) |
| period 토큰 | 만료 전에 갱신하면 정해진 기간만큼 TTL이 다시 채워지는 토큰. 갱신 없이 두면 만료한다 | [03장](../03-policies-and-tokens/README.md) |
| accessor | 토큰이나 secret-id를 조회·폐기하는 관리용 식별자. 대응하는 원문 비밀이나 API 로그인 토큰으로 쓰는 값은 아니다 | [03장](../03-policies-and-tokens/README.md), [04장](../04-approle/README.md) |
| orphan 토큰 | 부모 토큰이 없는 토큰. 다른 토큰의 부모·자식 회수 관계에 묶이지 않아 별도의 수명·회수 관리가 필요하다 | [03장](../03-policies-and-tokens/README.md) |
| AppRole | 서비스가 역할 식별자와 로그인용 비밀로 인증해 토큰을 받는 방식. 비밀값을 조회하는 정책 검사는 로그인 뒤에도 적용된다 | [04장](../04-approle/README.md) |
| role_id, role-id | AppRole의 역할 식별자. 역할 이름 `app`과 서버가 발급한 role_id 문자열은 구별한다 | [04장](../04-approle/README.md) |
| secret_id, secret-id | AppRole 로그인용 비밀. 수명과 사용 횟수를 정할 수 있고, 로그인 뒤 받는 토큰과 다르다 | [04장](../04-approle/README.md) |
| 응답 래핑(response wrapping) | 실제 응답을 직접 보내는 대신 1회용 래핑 토큰으로 전달하는 기능. 한 번 풀면 같은 토큰으로 다시 풀 수 없다 | [04장](../04-approle/README.md) |
| 래핑 토큰(wrapping token) | 보관된 응답을 한 번 꺼내는 데 쓰는 토큰. `-wrap-ttl`은 이 토큰의 수명이며 안쪽 secret-id의 수명과 별개다 | [04장](../04-approle/README.md), [10장](../10-single-server/README.md) |

KV v2의 이름을 한 예로 이어 보면 `bao kv get secret/app/db`의 CLI 경로는 조회 API의 `secret/data/app/db`에 대응한다. Agent 템플릿에서는 그 응답의 `.Data.data.password`로 실제 값을 읽고 `.Data.metadata.version`으로 버전을 읽는다. 여기서 응답 안의 `metadata` 필드와 별도의 `secret/metadata/app/db` API 경로를 혼동하지 않는다.

`default` 자동 부착을 제외하는 `token_no_default_policy`는 [2.7.2 고정 소스의 토큰 설정](https://github.com/openbao/openbao/blob/9e0a0d3c3504a0a00b45e61355afac5e35c78379/sdk/helper/tokenutil/tokenutil.go#L99-L106)에서 확인할 수 있다. 10장의 역할은 이 제외 옵션을 켜지 않으며, 자기 토큰 회수는 `app-read`의 KV 읽기 권한과 별도로 `default` 정책에 의존한다.

## 3. Agent와 운영

| 용어 | 뜻 | 관련 실습 |
| --- | --- | --- |
| Agent | 앱 대신 로그인·토큰 갱신·파일 생성을 맡는 OpenBao 프로세스. 일회성 실행에서는 필요한 작업을 마치고 종료한다 | [05장](../05-agent/README.md) |
| auto_auth, auto-auth | Agent가 자동으로 로그인해 토큰을 얻도록 하는 설정 | [05장](../05-agent/README.md) |
| sink | Agent가 받은 **인증 토큰**을 기록하는 위치. 앱이 읽는 비밀 설정 파일과는 별개다 | [05장](../05-agent/README.md), [10장](../10-single-server/README.md) |
| 템플릿(template), 렌더링(rendering) | 틀에 조회한 값을 넣어 파일을 만드는 설정과 처리. 파일 생성이 끝나도 앱의 재읽기는 따로 필요할 수 있다 | [05장](../05-agent/README.md) |
| consul-template | Agent가 파일 생성에 사용하는 문법·도구 계열 이름. 이 실습 때문에 별도 Consul 서버를 설치할 필요는 없다 | [05장](../05-agent/README.md) |
| tmpfs | 메모리 기반 파일 시스템. 영구 저장 용도로 쓰지 않으며 재부팅하면 내용이 사라진다. 공유 볼륨의 내용 유지 조건은 각 실습 구성을 따른다 | [05장](../05-agent/README.md), [10장](../10-single-server/README.md) |
| holder | 공유 tmpfs의 마운트를 유지하는 실습용 컨테이너. 비밀을 발급하거나 앱에 전달하는 프로그램은 아니다 | [05장](../05-agent/README.md), [10장](../10-single-server/README.md) |
| 감사 장치(audit device) | 감사 대상 API의 요청·응답을 기록하는 장치. 민감한 문자열은 기본적으로 HMAC 처리하지만 제외 경로와 필드 예외가 있다 | [09장](../09-operations/README.md) |
| HMAC | 비밀값을 사용해 계산한 비교용 지문. 감사 로그에서는 원문 문자열 대신 기록하며 같은 장치의 API로 비교값을 구한다 | [09장](../09-operations/README.md) |
| SHA-256 | 파일 등의 내용으로 해시 지문을 계산하는 함수. 앱 로그의 짧은 해시는 파일 변경 비교용이며 암호화가 아니다 | [05장](../05-agent/README.md), [10장](../10-single-server/README.md) |
| healthcheck, healthy | Compose가 정한 검사와 그 통과 상태. 파일 크기만 검사했다면 최신 값이나 실제 앱 연결까지 확인한 것은 아니다 | [05장](../05-agent/README.md) |

tmpfs라고 비밀이 어떤 조건에서도 디스크에 남지 않는 것은 아니다. Linux는 tmpfs 내용을 swap에 쓸 수 있다. [Docker tmpfs 문서의 주의](https://docs.docker.com/engine/storage/tmpfs/)와 실제 호스트의 swap·덤프 설정을 별도로 확인해야 한다. 이 스터디의 호스트 swap 상태는 확인하지 않았다. 컨테이너 전용 tmpfs 마운트와 local 드라이버로 만든 이름 있는 공유 tmpfs의 수명도 구별한다.

## 4. TLS와 통신

| 용어 | 뜻 | 관련 실습 |
| --- | --- | --- |
| TLS | 서버와 클라이언트 사이의 통신을 보호하는 방식. 서버 인증서의 발급자 신뢰와 접속 이름 일치도 확인한다 | [06장](../06-tls-listener/README.md) |
| CA | 인증서를 발급·서명하는 인증기관. 클라이언트는 신뢰하는 CA 인증서를 서버 인증서 검증에 사용한다 | [06장](../06-tls-listener/README.md) |
| SAN | 인증서에 들어 있는 허용 DNS 이름·IP 주소 목록. CA를 신뢰해도 접속 이름이 여기에 없으면 이름 검증이 실패한다 | [06장](../06-tls-listener/README.md) |
| PKI | 인증서 발급·신뢰·갱신·폐기를 운영하는 공개키 기반 체계. 이 실습은 CA와 서버 인증서를 만드는 일부만 다룬다 | [06장](../06-tls-listener/README.md) |
| 서버 인증서 | 서버 이름·공개키·발급자 서명 등을 담아 클라이언트에게 제시하는 자료. 개인키와 달리 비밀로 감출 파일은 아니다 | [06장](../06-tls-listener/README.md) |
| TLS 개인키 | 인증서의 공개키와 짝인 비밀키. 서버가 보호하며 08장의 AES static seal 키와 용도·형식이 다르다 | [06장](../06-tls-listener/README.md), [08장](../08-static-seal/README.md) |
| 리스너(listener) | 서버가 요청을 받을 접속점을 정하는 설정. CLI가 접속할 주소인 `BAO_ADDR`와 구별한다 | [06장](../06-tls-listener/README.md), [07장](../07-unix-socket/README.md) |
| Unix 소켓 리스너 | 파일 경로를 접속점으로 사용하고 OS 파일 권한으로 접근을 나누는 로컬 API 리스너. 접속 뒤에도 토큰·정책 검사는 필요하다 | [07장](../07-unix-socket/README.md) |
| loopback, localhost | 해당 네트워크 공간에서 자기 자신에게 접속하는 주소. 각 컨테이너의 `127.0.0.1`은 서로 다른 접속 대상이다 | [07장](../07-unix-socket/README.md) |

## 5. 파일 권한과 실행 환경

| 용어 | 뜻 | 관련 실습 |
| --- | --- | --- |
| UID, GID | Linux 사용자와 그룹의 숫자 식별자. `1001:1000`은 UID 1001, GID 1000을 뜻하며 Windows 로그인 계정 번호가 아니다 | [07장](../07-unix-socket/README.md), [10장](../10-single-server/README.md) |
| 파일 모드 `0640` | 소유자 읽기·쓰기, 그룹 읽기, 다른 사용자 접근 금지. 디렉터리에 접근할 권한도 별도로 필요하다 | [10장](../10-single-server/README.md) |
| setgid | 디렉터리에 적용하면 새 파일이 디렉터리 그룹을 물려받는 권한 비트. `2750`은 `0750`에 이 비트를 더한 값이다 | [10장](../10-single-server/README.md) |
| umask | 새 파일·디렉터리의 기본 권한에서 제외할 비트. `027`이면 일반 파일은 통상 `0640`으로 만들어진다 | [10장](../10-single-server/README.md) |
| Docker 볼륨 마운트 | Docker가 관리하는 저장 공간을 컨테이너 경로에 연결하는 일. `:ro`는 그 연결을 읽기 전용으로 만든다 | [00장](../00-setup/README.md), [10장](../10-single-server/README.md) |
| Compose 프로필(profile) | 선택적으로 함께 활성화할 서비스의 묶음. 05장은 연속 실행에 `agent`, 일회성 실행에 `once`를 두고, 10장은 `app` 프로필을 사용한다 | [05장](../05-agent/README.md), [10장](../10-single-server/README.md) |
| PID 1, `init: true` | PID 1은 컨테이너의 첫 프로세스다. Compose의 `init: true`는 신호·자식 프로세스 처리를 돕는 작은 init을 앞에 둔다. OpenBao 저장소 초기화와 무관하다 | [05장](../05-agent/README.md) |
| 종료 코드(exit code) | 프로세스가 셸에 돌려주는 결과 번호. `bao status`의 0·1·2와 HTTP 응답의 403·503은 다른 층의 값이다 | [02장](../02-server-and-unseal/README.md), [문제 해결](troubleshooting.md) |
| Vault 표기 | OpenBao 설정의 `vault` 블록, 일부 오류 메시지·호환 파일명에 남아 있는 이름. 이 실습이 별도 Vault 서버로 바뀌었다는 뜻은 아니다 | [05장](../05-agent/README.md), [문제 해결](troubleshooting.md) |
