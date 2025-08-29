# Ollamacon 아키텍처 문서

## 📐 시스템 아키텍처 개요

Ollamacon은 SwiftUI 기반의 macOS 메뉴바 애플리케이션으로, Ollama 서버의 생명주기를 완전히 관리하는 시스템입니다.

## 🏗️ 아키텍처 다이어그램

```
┌─────────────────────────────────────────────────────────────┐
│                    Ollamacon App                            │
├─────────────────────────────────────────────────────────────┤
│  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐        │
│  │  Menu Bar   │  │  Dashboard  │  │  Settings   │        │
│  │    View     │  │    View     │  │    View     │        │
│  └─────────────┘  └─────────────┘  └─────────────┘        │
├─────────────────────────────────────────────────────────────┤
│                    AppVM (State Management)                │
├─────────────────────────────────────────────────────────────┤
│  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐        │
│  │   Brew      │  │ LaunchAgent │  │  OllamaAPI  │        │
│  │  Manager    │  │  Manager    │  │  Manager    │        │
│  └─────────────┘  └─────────────┘  └─────────────┘        │
├─────────────────────────────────────────────────────────────┤
│  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐        │
│  │   Shell     │  │  Keychain   │  │   Models    │        │
│  │  Interface  │  │   Helper    │  │  (Codable)  │        │
│  └─────────────┘  └─────────────┘  └─────────────┘        │
└─────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────┐
│                    External Systems                         │
├─────────────────────────────────────────────────────────────┤
│  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐        │
│  │  Homebrew   │  │ LaunchAgent │  │   Ollama    │        │
│  │   (brew)    │  │  (launchctl)│  │   Server    │        │
│  └─────────────┘  └─────────────┘  └─────────────┘        │
└─────────────────────────────────────────────────────────────┘
```

## 🧩 핵심 컴포넌트

### 1. AppVM (Application View Model)
**역할**: 애플리케이션의 중앙 상태 관리자

```swift
@MainActor
final class AppVM: ObservableObject {
    // 서비스 상태
    @Published var isInstalled: Bool
    @Published var isRunning: Bool
    @Published var runMode: RunMode
    
    // 설정 상태
    @Published var host: String
    @Published var modelsPath: String
    @Published var keepAlive: String
    
    // 모델 관리 상태
    @Published var tags: [OllamaModel]
    @Published var running: [OllamaRunningModel]
    
    // 엔진 설정
    @Published var engine: Engine
    @Published var turboAPIKey: String
}
```

**주요 기능**:
- 서비스 생명주기 관리 (시작/중지/재시작)
- 모델 관리 (다운로드/삭제)
- 설정 관리 및 적용
- 실시간 상태 모니터링

### 2. Manager Classes

#### BrewManager
**역할**: Homebrew를 통한 Ollama 설치 및 서비스 관리

```swift
final class BrewManager {
    static func installOllama() async throws
    static func installOllamaCask() async throws
    static func servicesStart() async throws
    static func servicesStop() async throws
    static func servicesRestart() async throws
}
```

#### LaunchAgentManager
**역할**: macOS LaunchAgent를 통한 백그라운드 서비스 관리

```swift
final class LaunchAgentManager {
    static func installAndLoad(env: [String: String]) throws
    static func unload() throws
    static func isLoaded() -> Bool
    static func renderPlist(env: [String: String]) -> String
}
```

**특징**:
- 사용자 공간에서 실행 (루트 권한 불필요)
- 환경 변수를 plist에 저장
- 자동 재시작 및 로그 관리

#### OllamaAPI
**역할**: Ollama 서버와의 HTTP API 통신

```swift
final class OllamaAPI: ObservableObject {
    func status() async -> Bool
    func tags() async -> [OllamaModel]
    func ps() async -> [OllamaRunningModel]
    func generateTest(model: String, prompt: String) async throws -> String
    func pull(name: String, onProgress: @escaping (Double, String) -> Void) async throws
    func deleteModel(name: String) async throws
}
```

### 3. Data Models

#### OllamaModel
```swift
struct OllamaModel: Identifiable, Codable {
    let name: String
    let modified_at: String?
    let digest: String?
    let size: Int64?
}
```

#### OllamaRunningModel
```swift
struct OllamaRunningModel: Identifiable, Codable {
    let name: String
    let size: Int64?
    let digest: String?
    let details: [String: String]?
}
```

### 4. Shell Interface
**역할**: 시스템 명령어 실행을 위한 추상화 계층

```swift
func sh(_ cmd: String, timeout: TimeInterval = 120) throws -> String
func which(_ name: String) -> String?
```

**특징**:
- `/bin/zsh -lc`를 통한 명령어 실행
- 타임아웃 지원
- 에러 처리 및 반환값 파싱

### 5. Keychain Helper
**역할**: API 키의 안전한 저장 및 관리

```swift
struct Keychain {
    static func save(key: String, value: String)
    static func load(key: String) -> String?
    static func delete(key: String)
}
```

## 🔄 실행 모드 아키텍처

### 1. LaunchAgent 모드 (권장)
```
Ollamacon App
     │
     ▼
LaunchAgentManager
     │
     ▼
launchctl load/unload
     │
     ▼
Ollama Server (백그라운드)
```

**특징**:
- 사용자 공간에서 실행
- 시스템 재부팅 시 자동 시작
- 환경 변수 영구 저장
- 로그 파일 자동 관리

### 2. Brew Services 모드
```
Ollamacon App
     │
     ▼
BrewManager
     │
     ▼
brew services start/stop
     │
     ▼
Ollama Server (백그라운드)
```

### 3. App-Managed 모드
```
Ollamacon App
     │
     ▼
Process.spawn()
     │
     ▼
Ollama Server (포그라운드)
```

## 🌐 네트워크 아키텍처

### 로컬 엔진
```
Ollamacon App ──HTTP──► Ollama Server (127.0.0.1:11434)
     │                        │
     ▼                        ▼
API Calls                Model Management
Status Check             Generate Requests
```

### Turbo 엔진
```
Ollamacon App ──HTTPS──► Ollama Turbo (ollama.com)
     │                        │
     ▼                        ▼
API Calls + Auth Token    Cloud Models
Status Check             Generate Requests
```

## 📊 상태 관리 플로우

### 1. 초기화 플로우
```
App Launch
     │
     ▼
AppVM.init()
     │
     ├── loadTurboKey()
     ├── applyEngine()
     └── refresh()
         │
         ├── checkInstallation()
         ├── checkRunningStatus()
         ├── fetchModels()
         └── updateSystemInfo()
```

### 2. 서비스 시작 플로우
```
User Clicks Start
     │
     ▼
AppVM.start()
     │
     ├── switch runMode
     │   ├── LaunchAgent: installAndLoad()
     │   ├── Brew: servicesStart()
     │   └── App-Managed: spawnAppManaged()
     │
     ├── waitForHealth()
     └── refresh()
```

### 3. 모델 관리 플로우
```
User Pulls Model
     │
     ▼
AppVM.pullModel()
     │
     ├── OllamaAPI.pull()
     ├── Progress Callback
     └── refresh()
```

## 🔒 보안 아키텍처

### 1. API 키 관리
- **저장**: macOS Keychain 사용
- **전송**: HTTPS + Bearer Token
- **삭제**: Keychain에서 완전 제거

### 2. 네트워크 보안
- **로컬**: HTTP (127.0.0.1)
- **클라우드**: HTTPS + TLS
- **CORS**: 설정 가능한 도메인 제한

### 3. 권한 관리
- **LaunchAgent**: 사용자 권한으로 실행
- **파일 접근**: 홈 디렉토리 내에서만
- **네트워크**: 아웃바운드 연결 허용

## 📈 성능 고려사항

### 1. 비동기 처리
- 모든 네트워크 작업은 `async/await` 사용
- UI 업데이트는 `@MainActor`에서 처리
- 백그라운드 작업은 별도 큐에서 실행

### 2. 메모리 관리
- `@Published` 프로퍼티로 반응형 UI
- 모델 데이터는 필요시에만 로드
- 로그 파일은 50KB로 제한

### 3. 네트워크 최적화
- 연결 풀링 및 재사용
- 타임아웃 설정 (기본 120초)
- 에러 재시도 로직

## 🔧 확장성 설계

### 1. 모듈화
- 각 Manager는 독립적인 책임
- API 인터페이스는 프로토콜 기반
- 설정은 중앙화된 상태 관리

### 2. 플러그인 아키텍처
- 새로운 엔진 타입 추가 가능
- 커스텀 실행 모드 지원
- 확장 가능한 모델 관리

### 3. 설정 시스템
- 환경 변수 기반 설정
- 런타임 설정 변경 지원
- 설정 검증 및 기본값

## 🐛 에러 처리 전략

### 1. 계층별 에러 처리
```
UI Layer ──► ViewModel ──► Manager ──► Shell/API
   │            │           │           │
   ▼            ▼           ▼           ▼
User Alert   Error State  Retry Logic  Error Code
```

### 2. 에러 타입
- `ShellError`: 명령어 실행 실패
- `NetworkError`: API 통신 실패
- `ConfigurationError`: 설정 오류

### 3. 복구 전략
- 자동 재시도 (네트워크 오류)
- 폴백 모드 (LaunchAgent → App-Managed)
- 사용자 알림 및 수동 복구 옵션

---

이 아키텍처는 확장성, 유지보수성, 사용자 경험을 고려하여 설계되었으며, macOS의 네이티브 기능을 최대한 활용합니다.
