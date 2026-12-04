# SmartRail — Railway Traffic Coordination Simulator

A five-member **Java Network Programming** project. A central Java server coordinates independent train
clients, predefined routes and exclusive track sections; the Control Center monitors and administers
the network.

> **Educational simulation only.** SmartRail is not railway signalling or safety software and must never be
> connected to real railway equipment.

## Networking concepts and who demonstrates them

| # | Member focus | Concepts (Java APIs) | Package(s) |
|---|---|---|---|
| 1 | NIO server & coordination | **Java NIO** `ServerSocketChannel`, `Selector`, `ByteBuffer`; TCP framing; atomic reservations | `nio`, `coordination` |
| 2 | Train client & IP | **TCP client** `Socket` + I/O streams; **IP addressing** `InetAddress`, IPv4/IPv6, ports | `tcpclient`, `ui/shell`, `ui/theme`, `ui/components` |
| 3 | UDP & multicast | **UDP** `DatagramSocket` discovery; **multicast** alerts; **heartbeat** timeout | `udp`, `multicast`, `heartbeat` |
| 4 | Security & resources | **TLS** `SSLContext`, `SSLServerSocket`, certificates; **URL/URLConnection** + HTTP | `tls`, `urlconnection` |
| 5 | Remote admin & handlers | **RMI**; custom **protocol handler** `smartrail://`; **content handlers** | `rmi`, `protocolhandler`, `contenthandler` |

## Architecture

One Control Center process hosts the server. Each train is its own process. Ports below are the defaults in `config/smartrail.properties`.

```mermaid
flowchart TB
    trains["Train client processes"]
    readers["Administration and resource clients"]

    subgraph cc ["Control Center process"]
        direction TB
        nio["NIO server, TCP 5000"]
        tls["TLS server, TCP 5443"]
        udp["UDP discovery, port 5001"]
        rmi["RMI admin, 1099 and 1100"]
        http["HTTP resources, port 8080"]
        scheme["smartrail://, TCP 5100"]
        control["Train control"]
        access["Administration and resources"]
        coord["Coordination"]
        mcast["Alert publisher, UDP 230.0.0.1:5002"]
        subs["Alert subscribers"]
    end

    trains --> nio
    trains --> tls
    trains --> udp
    readers --> rmi
    readers --> http
    readers --> scheme
    nio --> control
    tls --> control
    rmi --> access
    http --> access
    scheme --> access
    control --> coord
    access --> coord
    coord --> mcast
    mcast --> subs
```

The same system, class by class. The arrowhead is the receiver. A dashed arrow does not open a socket.

```mermaid
flowchart LR
    subgraph train ["Train client JVM, TR01 to TR04"]
        direction TB
        hs["HeartbeatSender, Member 3, every 3 s"]
        tc["TrainClient, Member 2, plain TCP or TLS"]
        disc["DiscoveryClient, Member 3"]
        sub["MulticastAlertSubscriber, Member 3"]
    end

    subgraph cc ["Control Center, one JVM"]
        direction TB
        sup["TrainProcessSupervisor, Member 3"]
        cfg["NetworkConfig, RailwayData, EventLog"]
        window["ControlCenterWindow"]
        nio["NioTrainServer, Member 1, TCP 5000"]
        tls["TlsTrainServer, Member 4, TLS 5443"]
        router["TrainMessageRouter"]
        hb["HeartbeatMonitor, Member 3, 10 s"]
        rail["RailwayServiceImpl"]
        udp["DiscoveryResponder, Member 3, UDP 5001"]
        mc["MulticastAlertPublisher, Member 3, 230.0.0.1:5002"]
        rmi["RmiAdminServer, Member 5, 1099 and 1100"]
        http["ResourceHttpServer, Member 4, HTTP 8080"]
        scheme["SmartRailResourceServer, Member 5, TCP 5100"]
        admin["RmiAdminClient and ResourceClient"]
        httpClient["HTTP / URL client"]
        schemeClient["smartrail:// client"]
    end

    sup -.-> train
    window --> admin
    cfg --> router
    router --> rail
    tc -->|plain TCP 5000| nio
    tc -->|TLS 5443| tls
    nio --> router
    tls --> router
    hs -.->|HEARTBEAT on the open session| tc
    router -->|recordHeartbeat| hb
    hb -->|markInactive| rail
    disc -->|UDP 5001| udp
    mc -->|multicast| sub
    rail -->|emergency alerts| mc
    admin -->|RMI| rmi
    admin -->|HttpURLConnection| http
    httpClient --> http
    schemeClient --> scheme
```

Sources: [report/diagrams/01-system-architecture.mmd](report/diagrams/01-system-architecture.mmd), [report/diagrams/02-overall-system-architecture.mmd](report/diagrams/02-overall-system-architecture.mmd). More detail: [docs/architecture.md](docs/architecture.md).

## The running window

Overview after the server has started. TR01 is connected on the plain session and is waiting at Colombo Fort.

![Control Center overview with the server running and TR01 waiting at Colombo Fort](report/figures/02-overview.png)

Network screen after Discover server. The reply names the computer and the two session ports, and the table lists each service that started.

![Network screen showing the UDP discovery reply and the service table](report/figures/03-network-discovery.png)

---

## Prerequisites

- **JDK 21** (`java`, `javaw`, `keytool` on `PATH`)
- **Maven 3.9+** (`mvn` on `PATH`, or Maven Wrapper)
- **Git Bash** (on Windows, required only if using the `.sh` helper scripts in `scripts/`)

> [!IMPORTANT]
> Always run commands from the **project root** (`SmartRail/`). Configuration paths (`config/smartrail.properties`, `config/railway-data.properties`) and certificate paths (`certs/*.p12`) are resolved relative to the working directory.

---

## How to build and test

Compile everything and run the JUnit 5 test suite:

```bash
mvn verify
```

---

## How to run the project

### Click to run

Install **JDK 21** and **Maven 3.9**, clone the project, then:

- **Mac:** double-click `SmartRail.app`
- **Windows:** double-click `SmartRail.bat`

The first click creates a private `.env` password file, creates the development certificates, compiles the project, and opens the Control Center. That first launch needs an internet connection and can take a few minutes. Later clicks open the window. `.env` and `certs/` stay on that computer.

If macOS says the app cannot be opened, right-click `SmartRail.app` and choose **Open**.

### Option 1 — Control Center from a terminal

The Control Center hosts the central server services in-process and launches each train as a **real separate JVM process**, streaming each train's console output into the UI. Everything during a demo is driven by button clicks.

**macOS / Linux / Windows Git Bash:**
```bash
scripts/run.sh controlcenter
```

**Windows PowerShell / Command Prompt (without Bash):**
```powershell
mvn -q -DskipTests compile dependency:copy-dependencies -DincludeScope=runtime -DoutputDirectory=target/dependency
javaw -cp "target/classes;target/dependency/*" com.smartrail.app.ControlCenterApp
```
*(Use `java` instead of `javaw` if you want console output in the terminal.)*

**From an IDE (IntelliJ IDEA / VS Code / Eclipse):**
Run `com.smartrail.app.ControlCenterApp` with the **working directory** set to the repository root.

See [docs/ui/demo-flow.md](docs/ui/demo-flow.md) for the step-by-step walkthrough.

---

### Option 2 — Headless multi-machine LAN mode

For testing or demonstrating across multiple machines on the same network, run the server and train clients headless (`scripts/run.sh` or `java` directly):

**On Machine 1 (central server, headless):**
```bash
scripts/run.sh server
```
*(Windows PowerShell without Bash: `java -cp "target/classes;target/dependency/*" com.smartrail.app.ServerApp`)*

**On Machine 2+ (train clients, headless):**
```bash
scripts/run.sh train TR01 -Dclient.server.host=<SERVER_LAN_IP>
scripts/run.sh train TR02 -Dclient.transport=TLS -Dclient.server.host=<SERVER_LAN_IP>
```
*(Windows PowerShell without Bash: `java -Dclient.server.host=<SERVER_LAN_IP> -cp "target/classes;target/dependency/*" com.smartrail.app.TrainClientApp TR01`)*

Available default trains in [`config/railway-data.properties`](config/railway-data.properties): `TR01`, `TR02`, `TR03`, `TR04`.

---

## TLS setup (certificates and passwords)

Plain TCP, UDP discovery, multicast alerts, HTTP resources, and RMI work out of the box. To enable **TLS** (`:5443`) and the Security & Resources TLS demo:

1. **Set the keystore and truststore password environment variables** (names are configured in [`config/smartrail.properties`](config/smartrail.properties)):

   **Git Bash / macOS / Linux:**
   ```bash
   export SMARTRAIL_KEYSTORE_PASSWORD="choose-a-password"
   export SMARTRAIL_TRUSTSTORE_PASSWORD="choose-a-password"
   ```

   **Windows PowerShell (current session):**
   ```powershell
   $env:SMARTRAIL_KEYSTORE_PASSWORD = "choose-a-password"
   $env:SMARTRAIL_TRUSTSTORE_PASSWORD = "choose-a-password"
   ```

2. **Generate local development certificates** (git-ignored, saved in `certs/`):
   ```bash
   scripts/generate-dev-certs.sh localhost <SERVER_LAN_IP>
   ```
   This creates `certs/server-keystore.p12`, `certs/client-truststore.p12`, and `certs/untrusted-keystore.p12` (used to demonstrate untrusted certificate rejection). For a multi-machine LAN demo, copy `certs/client-truststore.p12` to client machines and set `SMARTRAIL_TRUSTSTORE_PASSWORD` there.

If certificates or password environment variables are missing, the TLS service reports `NOT AVAILABLE` on startup while all other services continue running normally.

---

## Configuration and default ports

All network settings live in [`config/smartrail.properties`](config/smartrail.properties), and any key can be overridden per process with `-Dkey=value` (or `-Dsmartrail.config=<path>`). The fictional railway network (5 stations `ST01`–`ST05`, 8 directional sections, 4 routes `R01`–`R04`, 4 trains `TR01`–`TR04`, and schedules) lives in [`config/railway-data.properties`](config/railway-data.properties).

| Service | Concept / Owner | Protocol | Config key(s) | Default port |
|---|---|---|---|---|
| Train control (plain) | Java NIO `Selector` (M1) | TCP | `nio.tcp.port` | `5000` |
| UDP discovery | `DatagramSocket` broadcast (M3) | UDP | `udp.discovery.port` | `5001` |
| Multicast alerts | IP multicast (M3) | UDP multicast | `multicast.group`, `multicast.port` | `230.0.0.1:5002` |
| Train control (secure) | TLS / `SSLContext` (M4) | TLS over TCP | `tls.port` | `5443` |
| `smartrail://` resources | Custom protocol + content handler (M5) | TCP | `smartrail.resource.port` | `5100` |
| HTTP resources | `HttpServer` + `URLConnection` (M4) | HTTP | `http.resource.port`, `http.resource.base.path` | `8080` (`/api`) |
| Remote admin | Java RMI registry / object (M5) | RMI over TCP | `rmi.registry.port`, `rmi.service.port` | `1099` / `1100` |

Full configuration reference: [docs/configuration.md](docs/configuration.md).

---

## Troubleshooting & network notes

- **Windows Firewall:** Allow Java (`java.exe` / `javaw.exe`) on private/local networks, or open inbound TCP `5000`, `5443`, `5100`, `8080`, `1099`, `1100` and UDP `5001`, `5002` on the server host.
- **Wi-Fi / campus networks blocking multicast:** Set `multicast.unicast.fallback.enabled=true` in [`config/smartrail.properties`](config/smartrail.properties) (or pass `-Dmulticast.unicast.fallback.enabled=true`).
- **Broadcast discovery on hotspots:** Set `udp.discovery.broadcast.address` to your subnet's broadcast address if `255.255.255.255` is blocked.
- **Port already in use / `NOT AVAILABLE`:** Each service starts independently; check the Control Center status bar or event log for the exact reason and ensure no previous `ServerApp` or `ControlCenterApp` instance is still bound to those ports.

---

## Project layout

```
config/                 smartrail.properties (ports, hosts, timeouts) · railway-data.properties (model)
SmartRail.app/          Mac double-click launcher
SmartRail.bat           Windows double-click launcher
scripts/                run.sh · generate-dev-certs.sh (M4) · start-control-center.ps1
certs/                  locally generated keystores (git-ignored)
docs/                   architecture · protocol · configuration · ownership · git-workflow · test-plan · demo-script
docs/plan/              implementation plan: phases + per-member checklists
docs/modules/           one module README per member
docs/ui/                Control Center spec · design system · demo flow
src/main/java/com/smartrail/
  common/               SHARED, frozen contracts: config, protocol, model, service interfaces, resource, log
  app/                  launchers: ServerApp, TrainClientApp (headless) + ControlCenterApp (the one window)
  nio/  coordination/   Member 1
  tcpclient/            Member 2
  udp/  multicast/  heartbeat/          Member 3
  tls/  urlconnection/                  Member 4
  rmi/  protocolhandler/  contenthandler/   Member 5
  ui/shell/ (M2 windows + launcher + shared UiThreads) · ui/theme/ · ui/components/ (M2)
  ui/panels/            one screen per member (Overview/Map M1 · Trains M2 · Alerts+Network M3 · Security M4 · Admin M5)
src/test/java/com/smartrail/   same packages + testsupport/ (fakes for isolated testing)
```

## Team workflow

- UI & demo: [docs/ui/control-center-spec.md](docs/ui/control-center-spec.md) · [design system](docs/ui/design-system.md) · [demo flow](docs/ui/demo-flow.md)
- Plan and checklists: [docs/plan/README.md](docs/plan/README.md)
- Who owns which file: [docs/ownership.md](docs/ownership.md)
- Branches, PRs, contract changes: [docs/git-workflow.md](docs/git-workflow.md)
- AI assistant rules: [AGENTS.md](AGENTS.md), [CLAUDE.md](CLAUDE.md), member agents in `.claude/agents/`
