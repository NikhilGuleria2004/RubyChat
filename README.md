# Ruby Chat

A terminal chat app (curses-style UI, à la lazygit/btop/k9s) plus a
matching backend, wired together over a REST + WebSocket protocol.

**Runs natively on Windows, Linux, and macOS** — no native extensions
required for the UI or networking layers on either side. There's no
`curses` gem and no `async`/`falcon` reactor stack; both were replaced
with portable, pure-Ruby implementations (see "Cross-platform port"
below).

```
chat-app/
├── chat-client/   # terminal UI: pure-Ruby rendering engine + websocket client
└── chat-server/   # Sinatra + Puma backend, pure-Ruby websocket handling
```

## Requirements

- Ruby >= 3.4 on all platforms.
- **Windows only:** run from **Windows Terminal** (default on Windows 11,
  free from the Microsoft Store on Windows 10) rather than the legacy
  `cmd.exe`/old conhost window, for correct arrow-key and Unicode
  box-drawing support.
- No compiler/native toolchain needed — every dependency either ships
  precompiled Windows binaries (`sqlite3`, `bcrypt`) or is pure Ruby.

## Quick start

Two terminals, one machine:

```bash
# terminal 1 — backend
cd chat-server
bundle install
bin/server                     # http://0.0.0.0:4000

# terminal 2 — client
cd chat-client
bundle install
bin/chat
```

(On Windows, the commands are identical — just run them from Windows
Terminal with Ruby's `bin/` on your `PATH`, e.g. `ruby bin\server` and
`ruby bin\chat` also work if the shebang isn't picked up.)

Register an account from the client's welcome screen and you're in. See
`chat-server/README.md` for the full protocol reference, project layout,
and design notes (auto-accepted friend requests, presence, unread
counts, stranger-chat matchmaking, etc). See `chat-client/README.md` for
client-side keyboard shortcuts and architecture.

To try contacts/search/stranger-chat for real, run `bin/chat` in two
more terminals and register a second account.

## Cross-platform port

This codebase was originally built on `curses` (client) and
`async`/`async-websocket`/`falcon` (client + server) — all of which are
Unix-only (ncurses bindings, epoll/kqueue reactors, `Process.fork`) and
either fail to install or fail to run on native Windows. Both were
replaced with portable equivalents that keep the exact same
application-level architecture and public interfaces:

- **`chat-client/lib/termkit/curses_compat.rb`** — a from-scratch
  terminal engine (Ruby stdlib `io/console` + `io/wait` and hand-written
  ANSI escape codes) that implements the same `Curses`/`Curses::Window`
  API surface the UI code already called, including double-buffered,
  diffed rendering (no flicker) and arrow/page/shift-tab key parsing.
  No screen or widget file needed to change.
- **`chat-client/lib/network/ws_frame.rb` + `websocket.rb`** — a plain
  `TCPSocket`/`OpenSSL::SSL::SSLSocket` RFC 6455 WebSocket client
  running on a background thread, replacing `async`/`async-websocket`
  with the same `connect`/`disconnect`/`poll`/`send_json` interface.
- **`chat-server/lib/realtime/ws_frame.rb` + `raw_connection.rb`** +
  the rewritten **`chat-server/lib/server_app.rb`** — a Rack
  full-hijack based WebSocket handshake/framer, replacing
  `Async::WebSocket::Adapters::Rack`. The server now runs on **Puma**
  in threaded single-process mode (no `Process.fork`) instead of
  Falcon.

Every other file — models, services, Sequel/SQLite persistence, the
Sinatra REST API, screens, widgets — is unchanged.

