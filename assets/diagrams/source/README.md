# OpenBao 관계 그림 원본

이 디렉터리에는 `stack-diagram`의 `assets/template.html`을 바탕으로 만든 한국어 그림 원본이 있다. HTML에 아이콘과 실제 템플릿 서체를 포함하고, 그 HTML을 Chromium으로 캡처해 PNG를 만든다. 그림 안의 제목·설명도 PNG에 포함된다. 처음 만든 구성도 2개와 이후 보강한 개념도 11개를 함께 관리한다.

| 산출물 | 초점 | PNG 크기 |
| --- | --- | --- |
| `../agent-flow.html`, `../agent-flow.png` | 05장: 인증 자료 → 계속 실행하는 Agent → 비밀 파일 → 앱 | 2400 × 1660 |
| `../single-server.html`, `../single-server.png` | 10장: Unix 소켓, 일회성 Agent, GID 분리, 디스크와 tmpfs | 2400 × 1990 |

추가 개념도는 [그림 목록](../README.md#학습-개념을-풀어-보는-그림)에서 주제별로 찾는다. `ch02-`부터 `ch10-`까지의 초안은 한 그림의 초점을 키 계층·정족수·검사·자료 전달·상태 변화 중 하나로 좁히고, 본문 글자를 크게 쓴다. 본문 PNG는 좌우 스크롤과 원본 확대를 지원한다. 이 그림들은 설정·본문의 관계를 설명하며 실제 실행 결과 캡처가 아니다.

각 HTML 하단에 한국어 해설과 실제 Compose·HCL·README의 상대 링크가 있다. 05장의 일회성 변형과 10장의 로컬 TCP 리스너 등 생략한 요소도 해설에 적었다. 운영 실행을 증명하는 그림이 아니라 저장소 설정을 설명하는 개념도다.

## 다시 만들기

저장소 루트에서 실행한다. [문서 빌드 안내](../../../docs/authoring.md)의 `.venv-docs`를 먼저 만든 뒤 Playwright·Chromium을 추가한다. 아래 명령은 작업 당시의 임시 경로에 의존하지 않도록 새 가상환경 경로로 적었다. 전역 패키지 설치는 필요하지 않다.

```powershell
$Python = '.\.venv-docs\Scripts\python.exe'
& $Python -m pip install playwright
& $Python -m playwright install chromium
$Source = 'assets/diagrams/source'

$Names = @('agent-flow', 'single-server', 'ch02-key-hierarchy', 'ch02-unseal', 'ch03-policy', 'ch04-credentials', 'ch06-tls-checks', 'ch07-addresses', 'ch07-permissions', 'ch08-key-roles', 'ch08-rotation', 'ch09-snapshot', 'ch10-startup')
foreach ($Name in $Names) {
    & $Python "$Source/build.py" "$Source/$Name.draft.html" "$Source/icons" "assets/diagrams/$Name.html" --fonts "$Source/fonts"
    if ($LASTEXITCODE -ne 0) { throw "HTML build failed: $Name" }

    & $Python "$Source/render_png.py" "assets/diagrams/$Name.html" "assets/diagrams/$Name.png" --selector .canvas --scale 2 --single
    if ($LASTEXITCODE -ne 0) { throw "PNG render failed: $Name" }
}
```

다른 환경에서는 `$Python`만 해당 실행 파일로 바꾼다. `*.draft.html`을 수정한 뒤 반드시 `build.py → render_png.py → 실제 이미지 확인`을 거친다. `.canvas`의 크기와 SVG `viewBox`를 함께 유지한다. `--single`은 작성된 밝은 배경만 렌더링한다. 출력 HTML과 PNG를 따로 편집하지 않는다.

생성용 Python 코드에 한국어 문장을 넣는다면 UTF-8 `.py` 파일로 저장한 뒤 실행한다. Windows PowerShell의 기본 파이프로 `here-string | python -`처럼 전달하면 한국어가 `?`로 손실될 수 있다. HTML에 한글이 실제로 남아 있는지 확인한 뒤 PNG를 렌더링한다. 폰트를 바꾸는 것으로 원문 문자열의 손실을 복구할 수는 없다.

초안 자체에 템플릿의 CSS·노드·화살표 구조가 남아 있으므로 전체 템플릿이나 생성용 일회성 스크립트는 별도로 보관하지 않는다. 재생성에는 이 디렉터리의 초안, 두 빌드 스크립트, 아이콘, 서체만 필요하다. 한글은 설치된 `Malgun Gothic` 또는 `Noto Sans KR`을 사용한다. 한글 서체가 없는 렌더링 호스트에서는 먼저 해당 서체를 준비해야 한다. 외부 웹 서체는 요청하지 않는다.

## 출처와 라이선스

| 자원 | 출처·사용 방식 | 보존한 라이선스 |
| --- | --- | --- |
| 템플릿, `build.py`, `render_png.py` | [caru-ini/stack-diagram](https://github.com/caru-ini/stack-diagram). 설치된 스킬에서 복사한 빌드 스크립트는 수정하지 않았다. 초안은 템플릿을 한국어·밝은 배경·각 장의 관계로 수정했다. | [MIT](licenses/stack-diagram-MIT.txt) |
| `icons/openbao.svg` | [OpenBao 공식 artwork](https://github.com/openbao/artwork), commit `2387118edc846d2ec82ffd72409a3e0fe3be8519`의 [`color/openbao-single-color-square.svg`](https://github.com/openbao/artwork/blob/2387118edc846d2ec82ffd72409a3e0fe3be8519/color/openbao-single-color-square.svg). 색상·도형 변경 없이 크기만 조정했다. OpenBao 명칭·로고는 권리자의 상표다. | [CC BY 4.0](licenses/OpenBao-artwork-CC-BY-4.0.txt) |
| 나머지 SVG 8개 | [Lucide](https://lucide.dev/): `terminal`, `key-round`, `bot`, `file-json`, `app-window`, `plug`, `hard-drive`, `memory-stick`. 스킬의 `fetch_icons.py`로 가져왔으며 선 색상은 `#3d4660`, 두께는 `1.7`로 조정했다. | [ISC 및 포함된 Feather 고지](licenses/Lucide-ISC.txt) |
| `fonts/Geist.woff2` | 스킬에 포함된 Geist 1.800 variable Latin subset. 파일을 변경하지 않고 HTML에 포함했다. | [SIL OFL 1.1](fonts/OFL-Geist.txt) |
| `fonts/JetBrainsMono.woff2` | 스킬에 포함된 JetBrains Mono variable Latin subset. 파일을 변경하지 않고 HTML에 포함했다. | [SIL OFL 1.1](fonts/OFL-JetBrainsMono.txt) |

[icons/manifest.json](icons/manifest.json)에 각 파일의 다운로드 URL, 라이선스, 변경 사항, SHA-256을 기록했다. 실제 사용한 SVG를 보존하므로 재생성 시 네트워크 다운로드가 필요하지 않다. 맑은 고딕은 시스템 서체로만 사용하며 재배포하지 않는다.

## 검증 범위

- 2026-11-12: 실제 Compose·HCL·README와 10장의 실행 래퍼를 대조했다. Docker는 실행하지 않았다.
- 템플릿 기반 초안 → `build.py` → `render_png.py --scale 2 --single`을 두 그림에 적용했다.
- 최종 PNG와 브라우저에서 연 HTML의 전체 화면을 직접 확인했다. 화살표·상자 제목·노드 설명의 겹침을 수정한 뒤 다시 빌드·렌더링했다.
- HTML의 이미지·서체 로드, 미해결 토큰, 상대 링크, 캔버스 경계와 노드·화살표·라벨 충돌, 밝은 배경, 좁은 화면의 가로 스크롤을 확인했다.
- 파일 수정 범위는 `assets/diagrams/`다. 일회성 생성·검증 스크립트와 확인용 캡처는 작업 전용 임시 디렉터리에서 사용한 뒤 정리했다.
