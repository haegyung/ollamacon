# Ollamacon

**Ollamacon**은 macOS용 메뉴바 기반 Ollama 관리자 애플리케이션입니다. SwiftUI로 개발되었으며, Ollama의 설치, 실행, 설정, 모니터링을 완전히 UI를 통해 관리할 수 있습니다.

## 🚀 주요 기능

### 🔧 Ollama 관리
- **자동 설치**: Homebrew를 통한 Ollama CLI 및 앱 설치
- **다중 실행 모드**: LaunchAgent, Brew Services, App-Managed 모드 지원
- **실시간 모니터링**: 서버 상태, 모델 로딩 상태, 성능 지표 추적
- **설정 관리**: 환경 변수, 네트워크, 성능 설정을 UI로 관리

### 🤖 모델 관리
- **모델 다운로드**: UI를 통한 모델 pull/push 작업
- **모델 삭제**: 불필요한 모델 제거
- **실시간 상태**: 설치된 모델과 로딩된 모델 목록 표시
- **진행률 표시**: 다운로드 진행률과 상태 메시지

### 🌐 엔진 지원
- **로컬 엔진**: 로컬 Ollama 서버 연결
- **Turbo 엔진**: Ollama Turbo 클라우드 서비스 지원
- **API 키 관리**: Keychain을 통한 안전한 API 키 저장

### 📊 대시보드
- **실시간 대시보드**: 시스템 상태, 모델 정보, 로그 뷰어
- **빠른 테스트**: 모델과 프롬프트를 통한 즉시 테스트
- **자동 새로고침**: 5초 간격 자동 상태 업데이트

## 📋 시스템 요구사항

- **macOS**: 13.0 (Ventura) 이상
- **Xcode**: 15.0 이상
- **Swift**: 5.9 이상
- **SwiftUI**: 최신 버전

## 🛠️ 설치 및 빌드

### 1. 프로젝트 클론
```bash
git clone <repository-url>
cd ollamacon
```

### 2. Swift Package Manager로 빌드
```bash
swift build
```

### 3. 실행
```bash
swift run Ollamacon
```

### 4. Xcode에서 개발
```bash
open Package.swift
```

## 🎯 사용법

### 첫 실행
1. 애플리케이션을 실행하면 메뉴바에 뇌 아이콘이 나타납니다
2. 아이콘을 클릭하여 메인 메뉴를 엽니다
3. "Settings..." 버튼을 클릭하여 설정을 구성합니다

### Ollama 설치
1. **Settings** → **Install & Modes** 섹션에서:
   - "Install via Homebrew (CLI)" - 명령줄 버전 설치
   - "Install via Homebrew (App)" - GUI 앱 버전 설치
   - "Download DMG" - 공식 DMG 다운로드

### 서비스 시작/중지
1. **Run Mode** 선택:
   - **LaunchAgent**: 사용자 공간에서 백그라운드 실행 (권장)
   - **Brew Services**: Homebrew 서비스로 실행
   - **App-Managed**: 앱이 직접 관리하는 포그라운드 실행

2. **Start/Stop** 버튼으로 서비스 제어

### 모델 관리
1. **Dashboard** 열기 (메뉴에서 "Open Dashboard" 클릭)
2. **Model Management** 섹션에서:
   - 모델 이름 입력 (예: `llama3.2:latest`)
   - **Pull** 버튼으로 다운로드
   - **Delete** 버튼으로 삭제

### 설정 구성
- **Server & Networking**: API 호스트, CORS 설정
- **Performance & Limits**: Keep-alive, 병렬 처리, 큐 크기
- **Storage**: 모델 저장 경로
- **Engine**: 로컬 또는 Turbo 엔진 선택

## 🔧 고급 설정

### 환경 변수
다음 환경 변수들을 UI를 통해 설정할 수 있습니다:

- `OLLAMA_HOST`: API 서버 주소 (기본값: `127.0.0.1:11434`)
- `OLLAMA_MODELS`: 모델 저장 경로
- `OLLAMA_KEEP_ALIVE`: 모델 유지 시간 (예: `5m`, `0`, `-1`)
- `OLLAMA_MAX_LOADED_MODELS`: 최대 로딩 모델 수 (0=무제한)
- `OLLAMA_NUM_PARALLEL`: 병렬 처리 수
- `OLLAMA_MAX_QUEUE`: 최대 큐 크기
- `OLLAMA_ORIGINS`: CORS 허용 도메인 (CSV 형식)

### LaunchAgent 모드
- LaunchAgent는 사용자 공간에서 실행되며 루트 권한이 필요하지 않습니다
- 환경 변수는 LaunchAgent plist 파일에 저장됩니다
- 로그는 `~/Library/Logs/` 디렉토리에 저장됩니다

### Turbo 엔진
- Ollama Turbo 클라우드 서비스 사용
- API 키는 Keychain에 안전하게 저장됩니다
- 프리뷰 모델 지원 (예: `gpt-oss-20b`, `gpt-oss-120b`)

## 📁 프로젝트 구조

```
ollamacon/
├── Package.swift              # Swift Package Manager 설정
└── Sources/
    └── OllamaconApp.swift     # 메인 애플리케이션 코드
```

### 주요 컴포넌트
- **Models**: Ollama API 응답 구조체
- **Managers**: Brew, LaunchAgent, OllamaAPI 관리 클래스
- **Views**: SwiftUI 뷰 컴포넌트
- **AppVM**: 메인 애플리케이션 상태 관리

## 🔍 문제 해결

### 포트 충돌
- 포트가 이미 사용 중인 경우, `lsof` 명령으로 프로세스 확인
- 다른 Ollama 인스턴스가 실행 중일 수 있습니다

### 권한 문제
- LaunchAgent 모드에서는 루트 권한이 필요하지 않습니다
- App Sandbox를 활성화한 경우, 네트워크 및 파일 접근 권한을 허용해야 합니다

### 로그 확인
- **Reveal Logs** 버튼으로 로그 파일 위치 확인
- LaunchAgent 로그: `~/Library/Logs/ollamacon.out.log`
- 에러 로그: `~/Library/Logs/ollamacon.err.log`

## 🤝 기여하기

1. 이슈를 생성하거나 기존 이슈에 참여
2. Fork 후 기능 브랜치 생성
3. 변경사항 커밋 및 푸시
4. Pull Request 생성

## 📄 라이선스

이 프로젝트는 MIT 라이선스 하에 배포됩니다.

## 🔗 관련 링크

- [Ollama 공식 웹사이트](https://ollama.com)
- [Ollama GitHub](https://github.com/ollama/ollama)
- [SwiftUI 문서](https://developer.apple.com/documentation/swiftui)

---

**버전**: 0.1  
**개발자**: The Prometheus  
**최종 업데이트**: 2024년
