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

The same system, with the member who owns each part:

```mermaid
flowchart TB
    person["Person or external tool"]
    sup["Train supervisor, Member 3, starts each train"]

    subgraph tr ["Train process, one per train, TR01 to TR04"]
        direction LR
        disc["Discovery client, Member 3"]
        tc["Train client, Member 2, plain TCP or TLS"]
        hs["Heartbeat sender, Member 3, on the open connection"]
    end

    subgraph cc ["Control Center, one Java process"]
        direction TB
        subgraph listen ["Servers the trains talk to"]
            direction LR
            udp["Discovery responder, Member 3, UDP 5001"]
            nio["NIO train server, Member 1, plain TCP 5000"]
            tls["TLS train server, Member 4, port 5443"]
        end
        subgraph side ["Operator, records, and liveness"]
            direction LR
            adm["Admin client in the window"]
            rmi["RMI admin, Member 5, ports 1099 and 1100"]
            http["HTTP resources, Member 4, port 8080"]
            scheme["smartrail server, Member 5, TCP 5100"]
            hb["Heartbeat monitor, Member 3, no extra port"]
        end
        subgraph core ["Shared state"]
            direction LR
            cfg["Settings and event log"]
            router["Message router, train messages and heartbeats"]
            rail["Railway service, who holds each section"]
        end
        mc["Alert publisher, Member 3, multicast 230.0.0.1:5002"]
    end

    sub["Alert subscriber, Member 3, on each train"]

    sup -.-> tc
    disc --> udp
    tc --> nio
    tc --> tls
    hs --> router
    person --> http
    person --> scheme
    adm --> rmi
    adm --> http
    nio --> router
    tls --> router
    router --> rail
    cfg --> rail
    hb --> rail
    rmi --> rail
    http --> rail
    scheme --> rail
    rail --> mc
    mc --> sub
```

Sources: [report/diagrams/01-system-architecture.mmd](report/diagrams/01-system-architecture.mmd), [report/diagrams/02-overall-system-architecture.mmd](report/diagrams/02-overall-system-architecture.mmd). More detail: [docs/architecture.md](docs/architecture.md).

## The running window

Overview after the server has started. TR01 is connected on the plain session and is waiting at Colombo Fort.

![Control Center overview with the server running and TR01 waiting at Colombo Fort](report/figures/02-overview.png)

Network screen after Discover server. The reply names the computer and the two session ports, and the table lists each service that started.

![Network screen showing the UDP discovery reply and the service table](report/figures/03-network-discovery.png)

## Quick start

Requirements: **JDK 21**, **Maven 3.9+**. Run everything from the project root.

```bash
mvn verify                          # build + tests
scripts/run.sh controlcenter        # the single demo window - everything else is a button
```
The Control Center hosts the server services in-process and launches each train as a **real separate
JVM process**, streaming its console into the window; no terminal is needed during a demonstration.
See [docs/ui/demo-flow.md](docs/ui/demo-flow.md).

For a multi-machine LAN run the server and trains stay headless. The only window is the Control Center:
```bash
scripts/run.sh server               # machine 1: central server, no window
scripts/run.sh train TR01           # machine 2: headless train
```
Windows / IDE: run the `main` classes in `com.smartrail.app` with the project root as working directory, or
`java -cp target/classes com.smartrail.app.ServerApp` after `mvn compile`.

Override any setting per process: `scripts/run.sh train TR02 -Dclient.transport=TLS -Dclient.server.host=192.168.1.20`.
TLS needs local dev certificates first — see [docs/configuration.md](docs/configuration.md#tls-material).

Unimplemented services are reported as `NOT AVAILABLE` at server start-up; everything else keeps running, so
members can integrate one by one.

## Project layout

```
config/                 smartrail.properties (ports, hosts, timeouts) · railway-data.properties (model)
scripts/                run.sh · generate-dev-certs.sh (M4)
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
