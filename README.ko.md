<p align="center"><img src="assets/logo.svg" width="560" alt="Agent Handoff"></p>

[English](README.md) · **한국어**

# Agent Handoff

Git으로 개발하는 팀이나 개인이 코딩 에이전트 사이에서 작업을 인계하는 MIT 오픈소스 도구입니다.
Codex, Claude Code 및 CLI를 실행할 수 있는 에이전트가 같은 명령을 사용합니다.
비공개 PostgreSQL DB 하나에서 여러 프로젝트를 구분하며, 저장소와 대상 브랜치는 작업마다 지정합니다.
제품 설계·코드와 병합 증거는 Git에 남고, DB에는 짧은 작업 상태만 기록합니다.

## 구조

![Codex와 Claude Code 등은 공통 CLI를 사용합니다. 작업 상태는 PostgreSQL에, 설계와 소스 및 병합 증거는 Git에 있습니다.](assets/architecture.svg)

[설계 문서와 작업 상태 전이도](docs/design.md)에서 정상 인계, 차단, 장시간 무응답 후 재배정 흐름을 확인할 수 있습니다.
[최신 릴리스](https://github.com/Seungwoo321/agent-handoff/releases/latest)에는 Codex와 Claude용 ZIP이 따로 있습니다.

## 설치

- **공통 CLI:** Python 3.10 이상에서 저장소를 복제한 뒤 `pipx install .`로 설치합니다.
  로컬 자격 증명 설정과 선택 사항인 Claude 조회 도구도 쓰려면 `pipx install '.[desktop,claude]'`를 실행합니다.
  데스크톱 앱의 로컬 실행 환경에서도 CLI를 찾을 수 있어야 합니다.
- **Codex Desktop/CLI:** 저장소나 Codex 릴리스 ZIP을 푼 폴더를 로컬 마켓플레이스에 등록하고 **Agent Handoff**를 설치합니다.
  OpenAI 공식 문서의 ZIP 업로드는 개발자 제출 경로이며, 개인 앱의 직접 ZIP 업로드는 확인된 설치 방식으로 가정하지 않습니다.
- **Claude Code:** `/plugin marketplace add <복제한 폴더>` 다음 `/plugin install agent-handoff@agent-handoff`를 실행합니다.
  로컬 세션의 `claude --plugin-dir <복제한 폴더>`로도 스킬을 불러올 수 있습니다.
- **Claude Desktop:** 계정에서 맞춤 플러그인 업로드가 활성화되어 있으면 Customize → Plugins에서 Claude ZIP을 올립니다.
  플러그인을 설치해도 채팅 전용 환경이 로컬 CLI를 실행할 수 있는 것은 아닙니다. CLI 작업은 로컬 Claude Code에서 합니다.
  Claude의 선택형 접속 설정은 로컬 MCP 조회 도구용이며 CLI 설정으로 복사되지 않습니다.

공식 문서: [OpenAI 플러그인 패키징](https://developers.openai.com/plugins/build/plugins),
[데스크톱 플러그인 제출](https://developers.openai.com/plugins/deploy/desktop-only),
[Claude 플러그인 설치](https://support.claude.com/en/articles/13837440-use-plugins-in-claude),
[Claude 사용자 설정](https://code.claude.com/docs/en/plugins/manifest-reference#user-configuration).

## Neon·PostgreSQL 설정

[설치 및 검증 안내](docs/setup.md)에 따라 전용 DB를 정한 뒤 승인받은 마이그레이션만 최초 한 번 적용합니다.
이미 연결된 Neon 플러그인은 대상 DB 초기 설정과 조회에 재사용할 수 있습니다. 작업용 역할은 최소 권한으로 부여합니다.

CLI 접속 정보는 `agent-handoff configure --gui`(데스크톱 추가 패키지와 Tk 필요),
`agent-handoff configure`(마스킹된 터미널 입력), 또는 실행 환경의 `HANDOFF_DATABASE_URL` 비밀로 설정합니다.
`agent-handoff doctor`는 연결 상태만 출력합니다. 접속 문자열이나 인계 키를 채팅, 명령 인자, 공개 저장소에 넣지 마세요.
로컬 설정은 안전한 저장소를 사용할 수 없으면 평문으로 저장하지 않습니다.

## 사용 예시

```sh
agent-handoff create sample fix-preview \
  --repo github.com/example/sample --target main \
  --base-sha 0123456789abcdef0123456789abcdef01234567 \
  --design-ref 'docs/design.md@v2' --goal 'Fix preview cropping' \
  --done-when 'Merge checked fix; attach native visual evidence'
agent-handoff get sample fix-preview
export HANDOFF_LEASE="$(agent-handoff keygen)"
agent-handoff claim sample fix-preview --holder session-7 --platform codex-macos
agent-handoff checkpoint sample fix-preview --epoch 1 --next-step 'Run native smoke'
agent-handoff heartbeat sample fix-preview --epoch 1
```

후속 명령에는 배정 결과에서 받은 세대 번호(`epoch`)를 사용합니다. 같은 이름의 작업도 프로젝트 ID가 다르면 별개입니다.
`finish`는 Git에서 병합 커밋을 확인한 뒤 증거를 기록하는 명령이며 직접 병합하지 않습니다.

## 범위

이 도구는 세션을 자동으로 열거나 Slack에 연락하거나 Git 권한을 통제하지 않습니다.
다음 세션이 작업을 실제로 수락했는지 확인하는 것은 운영 도구의 책임입니다.
스킬을 설치해도 긴 대화 내역을 주입하거나 네트워크 작업을 자동으로 실행하는 훅은 없습니다.
