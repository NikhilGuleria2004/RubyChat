# Ruby Chat — Backend

A small, cross-platform backend that implements the exact REST +
WebSocket protocol expected by the `chat-client` terminal app:
registration/login, contacts, live 1:1 messaging, live user search,
friend requests, and random-stranger matchmaking. Runs unmodified on
Windows, Linux, and macOS.

## Stack

| Concern              | Library                                          |
|-----------------------|--------------------------------------------------|
| HTTP server            | `puma` (threaded, single-process, no forking)   |
| REST API                | `sinatra`                                      |
| WebSocket                | hand-rolled RFC 6455 over Rack full-hijack    |
| Persistence               | `sqlite3` via `sequel`                       |
| Passwords                  | `bcrypt`                                    |

Everything is a single process: Puma's threaded worker pool serves both
the plain HTTP requests (Sinatra) and the long-lived `/cable` WebSocket
connections, each hijacked connection owning its own thread. No
`Process.fork` is used anywhere, so this runs the same way on Windows as
on Unix (unlike the reactor/fork-based Falcon+Async stack this project
started with).

## Setup

```bash
cd chat-server
bundle install
bin/server                       # binds http://0.0.0.0:4000 by default
bin/server http://0.0.0.0:5000   # or pass a custom bind address
```

A SQLite database is created automatically at `data/chat.sqlite3` on
first boot (schema included, no separate migration step needed). Delete
that file to reset all data.

The bundled client's `config/default.json` already points at
`http://localhost:4000/api/v1` and `ws://localhost:4000/cable`, so the
two projects work together out of the box on one machine.

## Project layout

```
chat-server/
├── bin/server            # boots Puma (threaded, single-process)
├── config.ru              # Rack entrypoint, requires everything in order
├── data/                   # SQLite database lives here (gitignored)
└── lib/
    ├── db.rb                 # Sequel connection + schema
    ├── errors.rb              # Errors::ApiError hierarchy -> HTTP status
    ├── app_state.rb            # composition root (shared service instances)
    ├── server_app.rb            # routes /cable to WS, everything else to Api
    ├── api.rb                    # Sinatra REST routes
    ├── models/                    # Sequel::Model classes (thin, one per table)
    ├── services/                   # AuthService, ContactsService, MessagingService, SearchService
    └── realtime/
        ├── connection_registry.rb    # user_id -> live websocket connections
        ├── matchmaker.rb              # stranger-chat pairing queue
        ├── websocket_handler.rb        # per-connection lifecycle + event dispatch
        ├── ws_frame.rb                  # RFC 6455 frame encode/decode (pure Ruby)
        └── raw_connection.rb              # wraps a hijacked socket as a WS connection
```

Services never touch `Net::HTTP`-style plumbing or sockets directly; the
`ConnectionRegistry` is the only thing that knows how to write to a live
connection, mirroring the client's own "UI never talks to the network
directly" rule.

## REST API (`/api/v1`)

| Method | Path                        | Auth | Body / Query                         |
|--------|-----------------------------|------|---------------------------------------|
| POST   | `/auth/register`            | no   | `{username, password}`               |
| POST   | `/auth/login`                | no   | `{username, password}`              |
| POST   | `/auth/logout`                 | yes | –                                  |
| GET    | `/contacts`                      | yes | –                                |
| GET    | `/contacts/:id/messages`           | yes | –                              |
| GET    | `/users/search`                      | yes | `?q=`                        |
| POST   | `/friend_requests`                     | yes | `{user_id}`               |

Auth uses a bearer token: `Authorization: Bearer <token>`, exactly what
`Network::Api` sends once `Session#authenticated?` is true.

Errors are returned as `{"error": "message"}` with the same status codes
the client already handles: `401` invalid credentials, `409` duplicate
username, `422` validation errors, `404` not found.

## WebSocket (`/cable?token=<session token>`)

Client → server frames (already sent by the bundled services):

```jsonc
{ "type": "message", "to": 3, "body": "hey!" }
{ "type": "stranger.find" }
{ "type": "stranger.next" }
{ "type": "stranger.leave" }
{ "type": "stranger.message", "body": "hi" }
```

Server → client frames:

```jsonc
// direct message (sent to both sender and recipient)
{ "id": 12, "sender": "alice", "sender_id": 3, "conversation_id": 5,
  "body": "hey!", "sent_at": "2026-07-31T10:00:00+00:00" }

{ "type": "stranger.matched" }
{ "type": "stranger.message", "sender": "Stranger", "body": "hi",
  "sent_at": "..." }
{ "type": "stranger.disconnected" }
```

`conversation_id` is always "the other participant, from this
connection's point of view" — exactly the id the client already tracks
as `contact.id`, so `ChatScreen#handle_socket_event`'s matching logic
needs no changes.

## Design notes / simplifications

- **Friend requests auto-accept.** The client only has a "send request"
  flow with no inbox for incoming requests, so `POST /friend_requests`
  immediately links both users as mutual contacts. This keeps the whole
  flow demoable end-to-end; swap `ContactsService#add_mutual` for a real
  pending-request table if you want manual acceptance later.
- **Unread counts** are computed from `contacts.last_read_at`, which is
  bumped every time `GET /contacts/:id/messages` is called (i.e. whenever
  the client opens that conversation).
- **Online presence** is derived live from `ConnectionRegistry`, not
  stored — a user is "online" exactly when they have an open `/cable`
  connection.
- **Stranger chat state is in-memory only** (a waiting queue + a pairing
  map), matching the client's own ephemeral `Conversation.new(peer_id:
  nil, ...)` for stranger sessions. Restarting the server clears any
  waiting/paired users.
- **Passwords** are hashed with bcrypt; **tokens** are opaque
  `SecureRandom.hex(32)` values stored in a `sessions` table (no
  expiry — this is a local dev/demo backend, not a production auth
  system).

## Trying it out with two terminals

```bash
# terminal 1
cd chat-server && bundle install && bin/server

# terminal 2 & 3 (two separate users)
cd chat-client && bundle install && bin/chat
```

Register two different accounts in the two client terminals, use
"Search Users" in one to find the other and send a friend request
(auto-accepted), then open "Chat with Contacts" in both to talk live.
"Chat with Stranger" works the same way once two different logged-in
users are both waiting to be matched.
