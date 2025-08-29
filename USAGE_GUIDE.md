# Ollamacon 사용법 가이드

## 🚀 시작하기

### 첫 실행
1. **애플리케이션 실행**: `swift run Ollamacon` 또는 Xcode에서 실행
2. **메뉴바 확인**: 상단 메뉴바에 뇌 아이콘(🧠)이 나타납니다
3. **메뉴 열기**: 아이콘을 클릭하여 메인 메뉴를 엽니다

### 초기 설정
1. **Settings 열기**: 메인 메뉴에서 "Settings..." 버튼 클릭
2. **기본 설정 확인**: 현재 시스템 상태를 확인합니다
3. **필요시 Ollama 설치**: "Install & Modes" 섹션에서 설치 옵션 선택

## 📋 단계별 사용법

### 1단계: Ollama 설치

#### 방법 1: Homebrew CLI 설치 (권장)
```
Settings → Install & Modes → "Install via Homebrew (CLI)"
```
- 명령줄 도구만 설치
- 가벼우며 빠른 설치
- LaunchAgent 모드와 완벽 호환

#### 방법 2: Homebrew App 설치
```
Settings → Install & Modes → "Install via Homebrew (App)"
```
- GUI 애플리케이션 설치
- 별도의 Ollama 앱이 설치됨
- 시스템 트레이에 별도 아이콘 표시

#### 방법 3: 공식 DMG 다운로드
```
Settings → Install & Modes → "Download DMG"
```
- Ollama 공식 웹사이트로 이동
- 수동 설치 후 Ollamacon에서 관리

### 2단계: 실행 모드 선택

#### LaunchAgent 모드 (권장)
- **장점**: 
  - 사용자 공간에서 실행 (루트 권한 불필요)
  - 시스템 재부팅 시 자동 시작
  - 환경 변수 영구 저장
  - 로그 파일 자동 관리
- **사용법**: 메인 메뉴에서 "LaunchAgent" 선택 후 Start

#### Brew Services 모드
- **장점**: Homebrew의 서비스 관리 시스템 활용
- **사용법**: 메인 메뉴에서 "Brew Services" 선택 후 Start

#### App-Managed 모드
- **장점**: 앱이 직접 프로세스 관리
- **사용법**: 메인 메뉴에서 "App-Managed" 선택 후 Start
- **주의**: 앱을 종료하면 Ollama도 함께 종료됩니다

### 3단계: 서비스 시작

#### 기본 시작
1. 메인 메뉴에서 원하는 실행 모드 선택
2. **Start** 버튼 클릭
3. 상태가 "🟢 Running"으로 변경될 때까지 대기

#### 문제 해결
- **포트 충돌**: 다른 Ollama 인스턴스가 실행 중일 수 있습니다
- **권한 오류**: LaunchAgent 모드 사용 권장
- **타임아웃**: 네트워크 설정 확인

### 4단계: 모델 관리

#### 대시보드 열기
```
메인 메뉴 → "Open Dashboard"
```

#### 모델 다운로드
1. **Model Management** 섹션에서 모델 이름 입력
   - 예: `llama3.2:latest`, `codellama:7b`, `mistral:7b`
2. **Pull** 버튼 클릭
3. 진행률 바에서 다운로드 상태 확인

#### 모델 삭제
1. 모델 이름 입력
2. **Delete** 버튼 클릭
3. 확인 후 삭제 완료

#### 모델 목록 확인
- **Installed Models**: 다운로드된 모든 모델
- **Running Models**: 현재 메모리에 로딩된 모델

### 5단계: 모델 테스트

#### 빠른 테스트
1. **Quick Test** 섹션에서:
   - **Model**: 테스트할 모델 이름 입력
   - **Prompt**: 테스트 프롬프트 입력
2. **Run** 버튼 클릭
3. 결과를 하단 텍스트 영역에서 확인

#### 예시 프롬프트
```
"Hello, how are you?"
"Write a simple Python function to calculate factorial"
"Explain quantum computing in simple terms"
```

## ⚙️ 고급 설정

### 서버 및 네트워크 설정

#### OLLAMA_HOST
- **기본값**: `127.0.0.1:11434`
- **설정**: 다른 IP나 포트 사용 시
- **예시**: `0.0.0.0:11434` (모든 인터페이스에서 접근)

#### OLLAMA_ORIGINS (CORS)
- **용도**: 웹 애플리케이션에서 API 접근 허용
- **형식**: CSV로 여러 도메인 지정
- **예시**: `http://localhost:3000,https://myapp.com`

### 성능 및 제한 설정

#### OLLAMA_KEEP_ALIVE
- **기본값**: `5m`
- **설정**: 모델을 메모리에 유지하는 시간
- **옵션**:
  - `5m`: 5분간 유지
  - `0`: 즉시 언로드
  - `-1`: 영구 유지

#### OLLAMA_MAX_LOADED_MODELS
- **기본값**: `0` (무제한)
- **설정**: 동시에 로딩할 수 있는 최대 모델 수
- **예시**: `3` (최대 3개 모델만 메모리에 유지)

#### OLLAMA_NUM_PARALLEL
- **기본값**: `1`
- **설정**: 병렬 처리 요청 수
- **권장**: CPU 코어 수에 맞게 조정

#### OLLAMA_MAX_QUEUE
- **기본값**: `512`
- **설정**: 대기열 최대 크기
- **용도**: 동시 요청 처리 제한

### 저장소 설정

#### OLLAMA_MODELS
- **기본값**: `~/.ollama/models`
- **설정**: 모델 파일 저장 경로
- **주의**: 충분한 디스크 공간 확보 필요

### 엔진 설정

#### 로컬 엔진
- **설정**: Settings → Engine → "Local"
- **용도**: 로컬 Ollama 서버 사용
- **장점**: 완전한 프라이버시, 오프라인 사용 가능

#### Turbo 엔진
- **설정**: Settings → Engine → "Turbo"
- **용도**: Ollama Turbo 클라우드 서비스 사용
- **설정**:
  - **Turbo Base URL**: `https://ollama.com` (기본값)
  - **Turbo API Key**: Ollama 계정의 API 키
- **사용 가능 모델**: `gpt-oss-20b`, `gpt-oss-120b` (프리뷰)

## 🔍 모니터링 및 디버깅

### 실시간 상태 모니터링

#### 메인 메뉴에서 확인
- **서비스 상태**: 🟢 Running / 🔴 Stopped
- **설치 상태**: Ollama 설치 여부
- **시스템 정보**: Brew, Ollama 경로 및 버전
- **LaunchAgent 상태**: 로딩 여부

#### 대시보드에서 확인
- **API Ping**: 서버 응답 시간 (ms)
- **모델 통계**: 설치된/로딩된 모델 수
- **자동 새로고침**: 5초 간격 자동 업데이트

### 로그 확인

#### 로그 파일 위치
- **표준 출력**: `~/Library/Logs/ollamacon.out.log`
- **에러 로그**: `~/Library/Logs/ollamacon.err.log`

#### 로그 보기 방법
1. **메인 메뉴**: "Reveal Logs" 버튼 클릭
2. **대시보드**: 하단 "Logs" 섹션에서 실시간 확인
3. **Finder**: 직접 로그 파일 열기

### 문제 해결

#### 서비스가 시작되지 않는 경우
1. **포트 확인**: `lsof -i :11434` 명령으로 포트 사용 확인
2. **권한 확인**: LaunchAgent 모드 사용 권장
3. **로그 확인**: 에러 로그에서 구체적인 오류 메시지 확인

#### 모델 다운로드 실패
1. **네트워크 연결**: 인터넷 연결 상태 확인
2. **디스크 공간**: 충분한 저장 공간 확보
3. **모델 이름**: 올바른 모델 이름 사용 확인

#### API 연결 실패
1. **서비스 상태**: Ollama 서버가 실행 중인지 확인
2. **방화벽**: 로컬 방화벽 설정 확인
3. **프록시**: 회사 네트워크의 프록시 설정 확인

## 🎯 사용 팁

### 효율적인 모델 관리
1. **자주 사용하는 모델**: Keep-alive를 길게 설정
2. **대용량 모델**: 필요시에만 로딩
3. **모델 정리**: 사용하지 않는 모델 정기적 삭제

### 성능 최적화
1. **병렬 처리**: CPU 코어 수에 맞게 NUM_PARALLEL 조정
2. **메모리 관리**: MAX_LOADED_MODELS로 메모리 사용량 제한
3. **네트워크**: 로컬 사용 시 OLLAMA_HOST를 127.0.0.1로 설정

### 보안 고려사항
1. **API 키**: Turbo 사용 시 Keychain에 안전하게 저장
2. **네트워크 접근**: 필요시에만 외부 접근 허용
3. **CORS 설정**: 신뢰할 수 있는 도메인만 허용

## 🔧 고급 사용법

### 자동화 스크립트
```bash
# Ollama 서비스 시작
swift run Ollamacon --start

# 특정 모델 다운로드
swift run Ollamacon --pull llama3.2

# 서비스 상태 확인
swift run Ollamacon --status
```

### 환경 변수 직접 설정
```bash
export OLLAMA_HOST="0.0.0.0:11434"
export OLLAMA_KEEP_ALIVE="10m"
export OLLAMA_MAX_LOADED_MODELS="2"
```

### LaunchAgent plist 직접 편집
```bash
# plist 파일 위치
~/Library/LaunchAgents/com.theprometheus.ollamacon.plist

# 편집 후 재로드
launchctl unload ~/Library/LaunchAgents/com.theprometheus.ollamacon.plist
launchctl load ~/Library/LaunchAgents/com.theprometheus.ollamacon.plist
```

## 📚 추가 리소스

### 공식 문서
- [Ollama 공식 문서](https://ollama.com/docs)
- [Ollama 모델 라이브러리](https://ollama.com/library)
- [Ollama API 참조](https://github.com/ollama/ollama/blob/main/docs/api.md)

### 커뮤니티
- [Ollama GitHub](https://github.com/ollama/ollama)
- [Ollama Discord](https://discord.gg/ollama)
- [Ollama Reddit](https://reddit.com/r/ollama)

### 관련 도구
- [Ollama WebUI](https://github.com/ollama-webui/ollama-webui)
- [Open WebUI](https://github.com/open-webui/open-webui)
- [Ollama Desktop](https://github.com/ollama/ollama-desktop)

---

이 가이드를 통해 Ollamacon을 효과적으로 사용하여 Ollama를 관리하고 AI 모델을 활용할 수 있습니다. 추가 질문이나 문제가 있으면 이슈를 생성해 주세요.
