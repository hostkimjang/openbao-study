# OpenBao 관계 그림

밝은 배경의 한국어 관계도다. HTML에는 그림 읽는 법과 실제 설정 파일의 출처도 포함했다.

| 그림 | HTML | PNG |
| --- | --- | --- |
| 05장: 운영자 → 인증 자료(tmpfs) → Agent → 비밀 파일(tmpfs) → 앱 | [agent-flow.html](agent-flow.html) | [agent-flow.png](agent-flow.png) |
| 10장: Unix 소켓, 일회성 Agent, 서로 다른 GID, 디스크와 tmpfs | [single-server.html](single-server.html) | [single-server.png](single-server.png) |

- [원본·출처·재생성 방법과 검증 범위](source/README.md): 템플릿 → `build.py` → `render_png.py` → 실제 이미지 확인 순서와 실행 명령.
- [아이콘 출처·라이선스·SHA-256](source/icons/manifest.json): [OpenBao 공식 artwork](https://github.com/openbao/artwork)와 [Lucide](https://lucide.dev/)를 사용했다.
- 보존한 라이선스: [OpenBao CC BY 4.0](source/licenses/OpenBao-artwork-CC-BY-4.0.txt), [Lucide ISC·Feather MIT](source/licenses/Lucide-ISC.txt), [stack-diagram MIT](source/licenses/stack-diagram-MIT.txt), [Geist OFL](source/fonts/OFL-Geist.txt), [JetBrains Mono OFL](source/fonts/OFL-JetBrainsMono.txt).

두 PNG는 최종 HTML에서 2배 크기로 렌더링한 뒤 직접 열어 겹침과 잘림을 확인했다. Docker는 실행하지 않았다.

## 학습 개념을 풀어 보는 그림

다음 그림은 실행 화면이 아니라 본문·설정에 근거한 개념도다. 큰 구성도와 별도로 헷갈리는 관계 하나씩을 보여 준다. 그림 HTML에는 읽는 순서와 근거 파일 링크가 있고, 책의 이미지에서는 원본 확대 경로를 제공한다.

| 장·초점 | HTML | PNG |
| --- | --- | --- |
| 02 키 계층과 API 토큰 구분 | [HTML](ch02-key-hierarchy.html) | [PNG](ch02-key-hierarchy.png) |
| 02 세 조각 중 두 조각 | [HTML](ch02-unseal.html) | [PNG](ch02-unseal.png) |
| 03 토큰·실제 경로·정책 검사 | [HTML](ch03-policy.html) | [PNG](ch03-policy.png) |
| 04 인증 자료의 전달과 소비 | [HTML](ch04-credentials.html) | [PNG](ch04-credentials.png) |
| 06 CA 신뢰와 SAN 검사 | [HTML](ch06-tls-checks.html) | [PNG](ch06-tls-checks.png) |
| 07 컨테이너별 주소 | [HTML](ch07-addresses.html) | [PNG](ch07-addresses.png) |
| 07 디렉터리·소켓 권한 | [HTML](ch07-permissions.html) | [PNG](ch07-permissions.png) |
| 08 static 키와 복구 키 | [HTML](ch08-key-roles.html) | [PNG](ch08-key-roles.png) |
| 08 키 교체 전후 | [HTML](ch08-rotation.html) | [PNG](ch08-rotation.png) |
| 09 스냅샷 전후 상태와 범위 | [HTML](ch09-snapshot.html) | [PNG](ch09-snapshot.png) |
| 10 기동 준비 단계 | [HTML](ch10-startup.html) | [PNG](ch10-startup.png) |
