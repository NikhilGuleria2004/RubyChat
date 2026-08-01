# Ruby Chat — Terminal Chat Client

A keyboard-driven, terminal-based chat client written in Ruby, styled after
tools like `lazygit`, `btop`, and `k9s`. No mouse support — everything is
navigable from the keyboard.

This repository is the **client only**. It expects a backend that exposes:

- A REST API (registration, login, contacts, message history, user search,
  friend requests) at the URL configured in `api_base_url`.
- A WebSocket endpoint for live messaging and stranger matchmaking at
  `ws_url`.

See [`docs/API_CONTRACT.md`](#expected-api-contract) below for the exact
shape of requests/responses the client sends and expects.

## Requirements

- Ruby >= 3.4 (developed/tested against 3.2 as well)
- Bundler
- Any terminal on Linux, macOS, or Windows. On Windows, use Windows
  Terminal (or another VT100-capable terminal) for correct arrow keys
  and Unicode box-drawing. No `ncurses`/native extension required — see
  "Cross-platform port" below.

## Setup

```bash
bundle install
./bin/chat
```

On first run, if no local session exists, you'll see the Welcome screen
(Register / Login / Exit). Once authenticated, your session token is stored
locally at `~/.ruby-chat/session.json` and you won't need to log in again
until you log out.

## Configuration

Defaults live in `config/default.json`. Local overrides (e.g. pointing at a
different server) live at `~/.ruby-chat/config.json` and are deep-merged
over the defaults:

```json
{
  "api_base_url": "https://chat.example.com/api/v1",
  "ws_url": "wss://chat.example.com/cable"
}
```

## Architecture

The app is layered so that **the UI never talks to the network directly**:

```
Screen  →  Service  →  Network::Client (Api / WebSocket)  →  Server
```

- **`lib/app.rb`** — owns the terminal lifecycle and the main event loop.
  Polls for keypresses on a short, non-blocking timeout so screens can
  also react to live websocket events (`Screen#tick`) without stalling
  input.
- **`lib/termkit/curses_compat.rb`** — a portable, pure-Ruby terminal
  rendering engine (stdlib `io/console`/`io/wait` + ANSI escapes) that
  implements the same `Curses`/`Curses::Window` API the rest of the app
  calls, so it's a drop-in replacement for the native `curses` gem and
  runs unmodified on Windows, Linux, and macOS.
- **`lib/router.rb`** — the only thing that instantiates screens.
  Screens call `router.navigate_to(SomeScreen)`, `router.back`, or
  `router.quit`; they never build one another directly.
- **`lib/ui/`** — one class per screen (`WelcomeScreen`, `LoginScreen`,
  `RegisterScreen`, `HomeScreen`, `ContactsScreen`, `SearchScreen`,
  `StrangerScreen`, `ChatScreen`), plus a shared `Popup` for modal
  errors/confirmations and reusable `widgets/` (`List`, `Menu`, `Input`,
  `SearchBox`, `StatusBar`, `ScrollView`, `ChatWindow`).
- **`lib/models/`** — plain value objects (`User`, `Message`, `Contact`,
  `Conversation`) with no network or UI knowledge.
- **`lib/network/`** — `Api` (the only class allowed to make raw HTTP
  calls, via `Net::HTTP`) and `WebSocket` (a plain RFC 6455 client over
  `TCPSocket`/`OpenSSL::SSL::SSLSocket`, running on a dedicated
  background thread and feeding inbound events into a thread-safe
  `Queue` so the UI thread never blocks on I/O). `Client` is a small
  facade combining the two.
- **`lib/services/`** — `AuthService`, `MessageService`, `SearchService`,
  `StrangerService`: the only layer allowed to call `Network::Client`.
  Screens call services; services never touch the terminal engine
  directly.
- **`lib/storage/`** — `Config` and `Session` persistence under
  `~/.ruby-chat/` (`%USERPROFILE%\.ruby-chat\` on Windows).

## Keyboard Controls

| Key         | Action                         |
|-------------|---------------------------------|
| ↑ / ↓       | Navigate lists / menus          |
| Enter       | Select / send                   |
| Esc         | Back                             |
| Tab         | Switch field (forms)            |
| Ctrl+C      | Quit                             |
| Ctrl+L      | Redraw screen                    |
| PgUp/PgDn   | Scroll chat history              |
| ↑ (in chat) | Edit your last message           |
| q           | Quit (Welcome / Home screens)    |

In Stranger Chat, type `/next` to skip to a new stranger, or `/leave` to
return home.

## Error Handling

All network failures (`Network::ApiError`, `Network::ConnectionError`,
`Network::TimeoutError`) are caught at the screen level and surfaced as a
`Popup` rather than crashing the app. Unexpected exceptions during input
handling are caught in `App#dispatch_key` and logged to
`~/.ruby-chat/error.log` instead of tearing down the terminal session.

## Expected API Contract

REST (all JSON, `Authorization: Bearer <token>` after login):

- `POST /auth/register` `{username, password}` → `{token, user: {id, username}}`
- `POST /auth/login` `{username, password}` → `{token, user: {id, username}}`
- `POST /auth/logout`
- `GET /contacts` → `{contacts: [{id, username, online, unread_count}]}`
- `GET /contacts/:id/messages` → `{messages: [{id, sender, body, sent_at}]}`
- `GET /users/search?q=...` → `{users: [{id, username, online}]}`
- `POST /friend_requests` `{user_id}`

WebSocket (JSON frames), client → server:

- `{type: "message", to, body}`
- `{type: "stranger.find"}` / `{type: "stranger.next"}` / `{type: "stranger.leave"}`
- `{type: "stranger.message", body}`

Server → client:

- `{type: "message", id, sender, sender_id, conversation_id, body, sent_at}`
- `{type: "stranger.matched"}`, `{type: "stranger.message", ...}`, `{type: "stranger.disconnected"}`

## Development Notes

- Keep methods under ~25 lines; prefer extracting a private method over
  growing one.
- UI classes must not `require 'net/http'`, reference `Network::WebSocket`
  internals, or touch `Network::*` directly — go through a `Services::*`
  object.
- Widgets should stay presentation-only (no network/service calls).
