# CoTuongOnline Back-End API & Realtime Hub Contract

Standalone Dart Back-End implementing the 20 assigned tasks (`MC 9`, `MC 12`, `MC 16`, `MC 17`, `MC 18`, `MC 21`, `MC 33`, `MC 37`, `MC 38`, `MC 46`, `MC 47`, `MC 48`, `MC 62`, `MC 63`, `MC 64`, `MC 75`, `MC 76`, `MC 77`, `MC 78`, `MC 79`).

---

## 1. Setup & Running

### Prerequisites
- Dart SDK `^3.14.0`
- MongoDB (local MongoDB instance or MongoDB Atlas cluster)

### Configuration
1. Copy `.env.example` to `.env` inside `backend/`:
   ```powershell
   Copy-Item backend/.env.example backend/.env
   ```
2. Configure `MONGODB_URI` (supports both `mongodb://...` and `mongodb+srv://...` for Atlas) and strong `JWT_ACCESS_SECRET` / `JWT_REFRESH_SECRET` values.

### Environment Variables

| Variable | Default | Purpose |
|---|---|---|
| `HOST` | `0.0.0.0` | HTTP/WS bind address |
| `PORT` | `8080` | HTTP/WS server port |
| `MONGODB_URI` | `mongodb://localhost:27017/cotuong_online` | MongoDB connection URI |
| `JWT_ACCESS_SECRET` | dev fallback | HS256 secret for Access Tokens (`MC 62`) |
| `JWT_REFRESH_SECRET` | dev fallback | HS256 secret for Refresh Tokens (`MC 62`) |
| `JWT_ACCESS_TTL_SECONDS` | `900` | Access Token lifetime in seconds (15m) |
| `JWT_REFRESH_TTL_SECONDS` | `604800` | Refresh Token lifetime in seconds (7d) |
| `BCRYPT_COST` | `10` | `bcrypt` cost factor (`MC 62`) |
| `OTP_TTL_SECONDS` | `300` | OTP expiry window in seconds (5m, `MC 47`) |
| `OTP_MAX_ATTEMPTS` | `5` | Max failed OTP verification attempts before lock (`MC 47`) |
| `CLEANUP_CRON` | `*/15 * * * *` | Cron schedule for unactivated account purge (`MC 9`) |
| `UNACTIVATED_ACCOUNT_TTL_HOURS` | `24` | Age threshold before deleting `deactive` accounts (`MC 9`) |
| `DEFAULT_TIME_CONTROL_SECONDS` | `600` | Default per-side clock seconds |
| `DEFAULT_INCREMENT_SECONDS` | `0` | Default per-move increment seconds |
| `CLOCK_SYNC_INTERVAL_MS` | `1000` | Interval for `game:clock_sync` ticks (`MC 77`) |
| `RECONNECT_GRACE_SECONDS` | `60` | Disconnect grace timer before forfeit (`MC 79`) |
| `ROOM_CACHE_IDLE_TTL_SECONDS` | `1800` | Idle eviction TTL for non-playing rooms (`MC 16`) |
| `SMTP_HOST` | empty | SMTP server for OTP emails (`MC 50`); empty prints codes to the console |
| `SMTP_PORT` | `587` | SMTP port |
| `SMTP_USERNAME` / `SMTP_PASSWORD` | empty | SMTP account; keep only in `.env` |
| `SMTP_FROM` | `SMTP_USERNAME` | Sender address |
| `SMTP_SSL` | `false` | `true` for implicit TLS (usually port 465) |
| `AVATAR_DIR` | `data/avatars` | Where uploaded avatars are stored (`MC 66`) |
| `BANNED_WORDS_FILE` | `config/banned_words.txt` | One banned word per line, reloaded on change (`MC 130`) |

### Commands
```powershell
cd backend
dart pub get
dart run bin/server.dart
dart analyze
dart test
```

---

## 2. Front-End Aligned Board Coordinates & Piece Identifiers

- **Indexing:** 0-based `matrix[row][col]`, `row ∈ 0..9` (10 ranks, top to bottom), `col ∈ 0..8` (9 files, left to right).
- **Orientation:**
  - **Black (`side: "black"`, `isRed: false`)**: top (`rows 0..4`), Palace `rows 0..2, cols 3..5`.
  - **Red (`side: "red"`, `isRed: true`)**: bottom (`rows 5..9`), Palace `rows 7..9, cols 3..5`.
  - **River:** between `row 4` and `row 5`.
- **Opening Turn:** `"red"`.
- **Piece Object Schema:**
  ```json
  {
    "name": "帥",
    "isRed": true,
    "side": "red",
    "type": "general",
    "row": 9,
    "col": 4
  }
  ```
- **Piece Labels:**
  - Black: `將` (`general`), `士` (`advisor`), `象` (`elephant`), `馬` (`horse`), `車` (`chariot`), `砲` (`cannon`), `卒` (`soldier`)
  - Red: `帥` (`general`), `仕` (`advisor`), `相` (`elephant`), `傌` (`horse`), `俥` (`chariot`), `炮` (`cannon`), `兵` (`soldier`)

---

## 3. MongoDB Collections & Startup Indexes

Automatically initialized on startup by `IndexInitializer`:

| MC | Collection | Key Indexes |
|---|---|---|
| `MC 46` | `users` | `username` (unique), `email` (unique), `(status, createdAt)` |
| `MC 46` | `profiles` | `userId` (unique) |
| `MC 46` | `otps` | `(userId, purpose, createdAt: -1)`, `(email, purpose, createdAt: -1)`, `expiresAt` |
| `MC 46` | `refresh_tokens` | `tokenHash` (unique), `userId` |
| `MC 33` | `rooms` | `roomCode` (unique), `status` |
| `MC 33` | `room_members` | `(roomId, userId)` (unique compound), `userId` |
| `MC 33` | `room_invitations` | `(receiverId, status)`, `(roomId, receiverId, status)` |
| `MC 78` | `match_histories` | `(roomId, startedAt: -1)` |
| `MC 78` | `move_histories` | `(matchId, moveNumber)` (unique compound), `roomId` |

---

## 4. REST API Endpoints

All error responses share a uniform JSON shape:
```json
{
  "error": {
    "code": "ERROR_CODE",
    "message": "Human-readable explanation",
    "details": {}
  }
}
```

### Authentication & OTP (`MC 62`, `MC 63`, `MC 64`, `MC 47`, `MC 48`)

#### `POST /api/auth/login` (`MC 63`)
Authenticates via `username` or `email` and verifies `user.status == "active"`.

- **Request:**
  ```json
  {
    "identifier": "kythu01",
    "password": "secret123",
    "deviceInfo": "Flutter-Windows"
  }
  ```
  *(Also accepts `username` or `email` in place of `identifier`.)*
- **Response `200 OK`:**
  ```json
  {
    "accessToken": "<jwt>",
    "refreshToken": "<jwt>",
    "expiresIn": 900,
    "user": {
      "id": "...",
      "username": "kythu01",
      "email": "kythu01@example.com",
      "status": "active",
      "createdAt": "2026-12-17T10:00:00.000Z",
      "activatedAt": "2026-12-17T10:00:00.000Z",
      "updatedAt": "2026-12-17T10:00:00.000Z"
    },
    "profile": {
      "id": "...",
      "userId": "...",
      "displayName": "Ky Thu 01",
      "avatarUrl": null,
      "elo": 1200,
      "wins": 0,
      "losses": 0,
      "draws": 0,
      "updatedAt": "2026-12-17T10:00:00.000Z"
    }
  }
  ```
- **Errors:** `401 INVALID_CREDENTIALS`, `403 ACCOUNT_NOT_ACTIVATED`, `400 VALIDATION_ERROR`.

#### `POST /api/auth/refresh` (`MC 64`)
Validates refresh token against `refresh_tokens`, revokes the old token, and rotates a new pair.

- **Request:** `{ "refreshToken": "<jwt>", "deviceInfo": "..." }`
- **Response `200 OK`:** `{ "accessToken": "<jwt>", "refreshToken": "<jwt>", "expiresIn": 900 }`
- **Errors:** `401 REFRESH_TOKEN_INVALID`, `401 REFRESH_TOKEN_REVOKED`, `401 REFRESH_TOKEN_EXPIRED`, `403 ACCOUNT_NOT_ACTIVATED`.

#### `POST /api/auth/logout` (`MC 64`)
Revokes the active session token (`revokedAt = now`). Accepts `{ "refreshToken": "<jwt>" }` and/or `Authorization: Bearer <accessToken>`.

- **Response `200 OK`:** `{ "success": true, "revokedAt": "2026-12-17T10:05:00.000Z" }`
- **Errors:** `401 UNAUTHORIZED`, `401 REFRESH_TOKEN_INVALID`.

#### `POST /api/auth/forgot-password` (`MC 48`, `MC 47`)
Invalidates previous active reset OTPs for the account, generates a 6-digit OTP (hashed in `otps`, 5-minute TTL), and dispatches via `OtpDeliveryService` (console log adapter by default).

- **Request:** `{ "email": "kythu01@example.com" }`
- **Response `200 OK`:**
  ```json
  {
    "success": true,
    "email": "kythu01@example.com",
    "expiresAt": "2026-12-17T10:05:00.000Z",
    "maxAttempts": 5
  }
  ```
- **Errors:** `400 VALIDATION_ERROR`, `404 ACCOUNT_NOT_FOUND`.

#### `POST /api/auth/verify-otp` (`MC 47`, `MC 48`)
Validates OTP against 5-minute TTL and 5-attempt lock rules.

- **Request:** `{ "email": "kythu01@example.com", "otp": "123456" }`
- **Response `200 OK`:** `{ "valid": true, "email": "kythu01@example.com", "expiresAt": "..." }`
- **Errors:** `400 OTP_NOT_FOUND`, `400 OTP_EXPIRED`, `400 OTP_ALREADY_USED`, `400 OTP_INVALID` (includes `details.remainingAttempts`), `429 OTP_MAX_ATTEMPTS_EXCEEDED`.

#### `POST /api/auth/reset-password` (`MC 47`, `MC 48`)
Verifies OTP, marks OTP `isUsed = true`, updates `users.passwordHash` via `bcrypt`, and revokes all active refresh tokens for that user.

- **Request:** `{ "email": "kythu01@example.com", "otp": "123456", "newPassword": "newPassword123" }`
- **Response `200 OK`:** `{ "success": true, "message": "Password has been reset successfully." }`

---

### Xiangqi Board (`MC 12`, `MC 16`)

#### `GET /api/boards` and `GET /api/boards/:roomId`
- Missing, empty, or `"null"` `roomId` (query `?roomId=...` or path `/api/boards/null`) returns a fresh 10×9 standard starting board (`source: "default"`, 32 pieces).
- Provided `roomId` reads from `RoomBoardCache` (`source: "cache"`), or initializes & caches from MongoDB `rooms` (`source: "initialized_from_room"`). Returns `404 ROOM_NOT_FOUND` if the room does not exist.

- **Response `200 OK`:**
  ```json
  {
    "roomId": "room-100",
    "matchId": null,
    "source": "cache",
    "status": "waiting",
    "activeTurn": "red",
    "moveCount": 0,
    "clocks": {
      "redRemainingMs": 600000,
      "blackRemainingMs": 600000,
      "incrementMs": 0
    },
    "rows": 10,
    "cols": 9,
    "riverBetweenRows": [4, 5],
    "palaces": {
      "black": { "minRow": 0, "maxRow": 2, "minCol": 3, "maxCol": 5 },
      "red": { "minRow": 7, "maxRow": 9, "minCol": 3, "maxCol": 5 }
    },
    "pieceCount": 32,
    "pieces": [],
    "matrix": []
  }
  ```

---

### Room Invitations (`MC 38`)
All invitation endpoints require `Authorization: Bearer <accessToken>`.

#### `POST /api/rooms/:roomId/invitations`
Creates a pending invitation and pushes `invitation:received` to the receiver's active WebSocket sessions.
- **Request:** `{ "receiverId": "<userId>" }`
- **Response `201 Created`:** `{ "invitation": { "id", "roomId", "senderId", "receiverId", "status": "pending", "createdAt", "respondedAt": null } }`
- **Errors:** `404 ROOM_NOT_FOUND`, `404 ACCOUNT_NOT_FOUND`, `403 FORBIDDEN`, `409 ROOM_INVALID_STATUS`, `409 ROOM_FULL`, `409 ALREADY_ROOM_MEMBER`, `409 INVITATION_ALREADY_PENDING`.

#### `GET /api/invitations/pending`
Lists pending invitations for the authenticated user.
- **Response `200 OK`:** `{ "invitations": [ ... ] }`

#### `POST /api/invitations/:invitationId/accept`
Verifies receiver, marks invitation `accepted`, adds user to `room_members`, pushes `invitation:accepted` to sender, and broadcasts `room:members_updated` + `room:state_sync` to the room.
- **Response `200 OK`:** `{ "invitation": {...}, "room": {...}, "members": [...] }`

#### `POST /api/invitations/:invitationId/reject`
Verifies receiver, marks invitation `rejected`, and pushes `invitation:rejected` to sender.
- **Response `200 OK`:** `{ "invitation": {...} }`

---

## 5. Realtime WebSocket Hub Protocol (`MC 37`, `MC 38`, `MC 18`, `MC 77`, `MC 79`)

### Connection & Authentication
- **Endpoint:** `ws://<host>:<port>/ws/hub?token=<accessToken>` *(or `Authorization: Bearer <accessToken>` header)*
- Rejects missing/invalid/expired JWT with HTTP `401` before WebSocket upgrade.
- Message envelope (both directions):
  ```json
  {
    "event": "<event_name>",
    "data": {}
  }
  ```

### Client → Server Events

| Event | Payload (`data`) | Description |
|---|---|---|
| `room:join` | `{ "roomId": "...", "role": "red\|black\|spectator?" }` | Join/subscribe to room; auto-restores if disconnected active player (`MC 37`, `MC 79`) |
| `room:leave` | `{ "roomId": "..." }` | Leave room; during active match starts disconnect grace instead of destroying state (`MC 37`, `MC 79`) |
| `room:ready` | `{ "roomId": "...", "isReady": true }` | Toggle player readiness (`MC 37`) |
| `room:start` | `{ "roomId": "..." }` | Start match when both Red & Black are ready; initializes cache, match history, and clocks (`MC 37`, `MC 77`, `MC 78`) |
| `room:reconnect` | `{ "roomId": "..." }` | Explicitly restore disconnected player session and fetch authoritative snapshot (`MC 79`) |
| `game:make_move` | `{ "roomId": "...", "fromRow": 9, "fromCol": 4, "toRow": 8, "toCol": 4 }` | Validate (`MC 17`, `MC 21`, `MC 75`, `MC 76`), persist (`MC 78`), update clocks (`MC 77`), and broadcast (`MC 18`) |

### Server → Client Events

| Event | Recipients | Payload Highlights |
|---|---|---|
| `hub:connected` | Connecting socket | `{ connectionId, userId, username }` |
| `hub:error` | Sender socket | `{ event?, code, message }` |
| `room:state_sync` | Room subscribers | `{ room, members, gameState }` |
| `room:members_updated` | Room subscribers | `{ roomId, members }` |
| `invitation:received` | Receiver sockets | `{ invitation, room }` |
| `invitation:accepted` | Sender sockets | `{ invitation }` |
| `invitation:rejected` | Sender sockets | `{ invitation }` |
| `game:move_rejected` | Sender socket ONLY | `{ roomId, reasonCode, message, move? }` |
| `game:move_broadcast` | Room subscribers | `{ roomId, matchId, moveNumber, turnSide, nextTurn, move, check, clocks, status, board, timestamp }` |
| `game:clock_sync` | Room subscribers | `{ roomId, activeTurn, redRemainingMs, blackRemainingMs, serverTime }` |
| `room:player_disconnected` | Room subscribers | `{ roomId, userId, side, disconnectedAt, graceSecondsRemaining }` |
| `room:player_reconnected` | Room subscribers | `{ roomId, userId, side, reconnectedAt }` |
| `game:state_restored` | Reconnected socket | `{ roomId, matchId, status, activeTurn, moveCount, clocks, players, board, moveHistory, restoredAt }` |
| `game:ended` | Room subscribers | `{ roomId, matchId, winnerSide, endReason: "checkmate\|timeout\|disconnect_forfeit", endedAt, clocks }` |

---

## 6. Extensible Move Engine (`MC 17`, `MC 21`, `MC 75`, `MC 76`)

- `PieceRuleRegistry.assignedDefaults()` registers all seven piece rules: General (`MC 17`), Advisor (`MC 21`), Horse (`MC 23`), Elephant (`MC 24`), Chariot (`MC 25`), Cannon (`MC 26`) and Soldier (`MC 27`).
- Unregistered piece types cleanly return `reasonCode: "PIECE_RULE_NOT_REGISTERED"`.
- Future piece rules implement `PieceMoveRule` and register via `registry.register(rule)` with zero changes to `MoveValidator` (`MC 75`) or `CheckEvaluator` (`MC 76`).
- Every move runs through bounds check, turn/ownership check, friendly-capture block, piece geometry delegation, board-copy simulation, **Flying General (`FLYING_GENERAL`)**, and **Self-Check (`SELF_CHECK`)**.

---

## 7. Background Job (`MC 9`)

- `UnactivatedAccountCleanupJob` runs via `cron` (`CLEANUP_CRON`, default `*/15 * * * *`).
- Calls `UnactivatedAccountCleanupService.purgeExpiredUnactivatedAccounts()` to permanently delete `users` where `status == "deactive"` and `createdAt <= now - 24h`, cascading deletion to linked `profiles` and `otps`.

---

## 8. Accounts, Rooms, Chat, Calls and Computer Games

Errors keep the format `{ "error": { "code", "message", "details"? } }`.
Form errors list every wrong field in `details.fields` (field name → Vietnamese message).

### 8.1 Accounts (`MC 7`, `MC 8`, `MC 49`–`MC 52`)

| Method | Path | Body | Success |
|---|---|---|---|
| `POST` | `/api/auth/register` | `username`, `email`, `password`, `confirmPassword`, `fullName`, `acceptedTerms`, optional `phone`, `birthDate` (`yyyy-MM-dd`), `gender` (`male`/`female`/`other`), `avatar` (base64) | `201 { success, email, expiresAt }` |
| `POST` | `/api/auth/activate` | `email`, `code` | `200 { success }` |
| `POST` | `/api/auth/resend-otp` | `email` | `200 { success, expiresAt, maxAttempts }` |

- Username: 6–30 letters, digits or `_`; unique ignoring case. Password: 8–64 with upper, lower, digit and symbol.
- `409 ACCOUNT_EXISTS` when only duplicates are wrong, otherwise `400 VALIDATION_ERROR`.
- A new code is allowed once per 60 s (`429 OTP_RESEND_TOO_SOON`, `details.retryAfterSeconds`).
- `502 EMAIL_SEND_FAILED` with `details.accountCreated` means the account exists; ask for a new code.

### 8.2 Profile and avatar (`MC 65`, `MC 66`), bearer token required

| Method | Path | Body |
|---|---|---|
| `GET` | `/api/users/me` | |
| `PUT` | `/api/users/me` | any of `fullName`, `phone`, `birthDate`, `gender`, `avatar` |
| `PUT` | `/api/users/me/avatar` | `avatar`: base64 JPG, PNG or WebP, at most 2 MB |
| `DELETE` | `/api/users/me/avatar` | |
| `GET` | `/avatars/<file>` | public |

### 8.3 Rooms (`MC 34`–`MC 36`)

| Method | Path | Body / query |
|---|---|---|
| `POST` | `/api/rooms` | `name` (5–50), `type` (`public`/`private`), `password` (4–16 if private), `color`, `timeMinutes` (5, 10, 15, 30; `0` or `null` = unlimited), `allowTextChat`, `allowVideoChat` |
| `GET` | `/api/rooms` | `search`, `status`, `timeMinutes` |
| `POST` | `/api/rooms/join` | `code`, `password` |
| `GET` | `/api/rooms/<id>` | |
| `POST` | `/api/rooms/<id>/leave` | leaving a running match resigns it |

A user is in one open room at a time (`409 ALREADY_IN_ROOM`). A room with one idle member closes after 30 minutes.

### 8.4 Match actions (`MC 72`, `MC 80`–`MC 84`)

| Hub event (client → server) | REST equivalent |
|---|---|
| `game:resign` | `POST /api/rooms/<id>/resign` |
| `game:draw_offer`, `game:draw_respond {accept}` | `POST .../draw-offer`, `.../draw-offer/respond` |
| `game:save_request`, `game:save_respond {accept}` | `POST .../save`, `.../save/respond` |
| `game:load_request {savedGameId}`, `game:load_respond {accept}` | `POST .../load`, `.../load/respond` |

Every hub event carries `roomId`. The server pushes `game:draw_offered`, `game:draw_declined`,
`game:save_requested`, `game:save_declined`, `game:paused`, `game:load_requested`,
`game:load_declined`, `game:loaded` and `game:ended`.
`endReason` is one of `checkmate`, `no_legal_moves`, `repetition`, `agreed_draw`, `resign`,
`timeout`, `disconnect_forfeit`.

Saved and finished games: `GET /api/saved-games?status=paused|finished`,
`GET /api/saved-games/<id>`, `DELETE /api/saved-games/<id>` (removes it from your list only).

### 8.5 Chat (`MC 103`, `MC 128`–`MC 131`)

- Client: `chat:send {roomId, content}`, `chat:recall {messageId}`, `chat:history {roomId, before?}`.
- Server: `chat:message`, `chat:history {roomId, before, hasMore, messages}`, `chat:recalled`.
- REST: `GET /api/rooms/<id>/messages?before=<seq>`, `DELETE /api/rooms/<id>/messages/<messageId>`.
- 500 characters at most, 5 messages per 5 seconds, recall within 5 minutes.

### 8.6 Voice and video calls (`MC 115`, `MC 135`)

- Client: `call:invite {video}`, `call:accept`, `call:reject`, `call:cancel`, `call:end`, `call:signal {signal}` (all with `roomId`).
- Server: `call:incoming`, `call:ringing`, `call:accepted`, `call:rejected`, `call:cancelled`, `call:ended {reason}`, `call:no_answer`, `call:signal`.
- Test page: `GET /poc/webrtc.html`. Media needs HTTPS (or `localhost`); only a public STUN server is configured.

### 8.7 Games against the computer (`MC 108`, `MC 132`–`MC 134`)

| Method | Path | Body |
|---|---|---|
| `POST` | `/api/bot-games` | `level` (`easy`/`medium`/`hard`), `color`, `timeMinutes`, `discardExisting` |
| `GET` | `/api/bot-games/current`, `/api/bot-games/<id>`, `/api/bot-games/stats` | |
| `POST` | `/api/bot-games/<id>/moves` | `fromRow`, `fromCol`, `toRow`, `toCol` |
| `POST` | `/api/bot-games/<id>/pause`, `resume`, `resign`, `undo`, `hint` | |

Undo and hint: unlimited on easy, 3 each on medium, none on hard. Games where they were used are flagged `assisted`.
