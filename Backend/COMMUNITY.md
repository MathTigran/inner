# Anonymous discussions

From Backend, use Python 3.11+ and install requirements.txt in a virtual environment. Start the standalone service with

```sh
umask 077
export COMMUNITY_DB=/absolute/path/to/community.sqlite
uvicorn app.community:app --host 127.0.0.1 --port 8080 --no-access-log
```

The parent directory must exist and be writable. Use a persistent volume for SQLite. Forward HTTPS traffic to this loopback service through a reverse proxy, limit request bodies to 32 KiB and disable request and access logging there. Configure Uvicorn to trust forwarded client addresses only from that proxy. Each address can make 12 successful submissions or reports per minute. A single Uvicorn process holds a keyed digest in memory for throttling. Expired counters are purged on the next write. The digest is never persisted. Restarting resets this limiter. Journal data and AI credentials are outside this service.

GET /posts serves up to 100 threads. GET /posts/{id}/replies returns up to 200 comments in reading order. To publish, POST a JSON text field and a random installation-specific X-Owner-Key header (32–256 characters) to either path. For a public reply to another comment include replyTo with that comment’s UUID. Only approved comments from the same thread can be targeted.

The iOS client keeps the ownership key in Keychain. The server stores its digest and can associate submissions, while other readers see no profile. The operator can see the client network address. Include the same key on reads to see your pending messages and apply blocks. POST /posts/{id}/block hides that author's contributions for this key. DELETE /posts/{id} removes an owned message. Deleting a thread removes its comments. DELETE /me removes this key's contributions and reader blocks.

## Moderation

Top-level posts enter a manual queue. Comments, including replies to comments, pass through a synchronous bilingual rules check before storage. Accepted replies return 201 with `pending: false`. The client should keep the editable draft on 422 (contact, conduct, spam or format), 429 (retry later) and 503 (check unavailable). A failed check stores no comment. Existing pending rows are never silently released on deployment.

The filter uses normalized text and patterns for some links, personal contact data, abuse, scams and hidden characters. It can miss harmful content and can flag legitimate text. It does not understand context. Maintain human moderation, reporting, blocking and a support channel. Never disable checks for a client-provided flag.

POST /posts/{id}/report hides a message for review. Build 16 sends a fresh UUID in X-Report-Receipt and the installation key. DELETE the same URL with the same two headers to withdraw that report. A 204 acknowledges withdrawal. A 404 means no matching active claim. Refresh the visible page after success. Other claims, legacy reports and pending approvals stay in force. Approval or deletion clears associated claims. The server stores a digest scoped to that action. The app keeps receipts in memory while the banner is available. Do not log either header.

Before deployment, back up SQLite. Service startup creates report_claims. Existing holds without a receipt remain moderator-only.

 Use the same COMMUNITY_DB as the running server in an authorized private terminal. Review the content before approving or removing each ID. Queue output contains user text. Keep it out of logs and tickets.

```sh
python -m app.review list
python -m app.review approve "$REVIEWED_UUID"
python -m app.review remove "$REVIEWED_UUID"
```

With the showcase Compose configuration use `docker compose exec community python review.py list` and the corresponding approve or remove command. A moderator must be available before opening the service to users.

## Operations

Start the optional [operator console](../deploy/native/moderate.py) over a private interactive SSH session with the community database configured. It expects a native installation in /opt/theinner and a database at /var/lib/theinner-community/community.sqlite. The Compose alternative uses the review commands above. Keep the queue private.

The iOS feed checks every 15 seconds while visible and on reconnect. An ETag represents only the reader-visible results. No reader receives a public author identifier. The operator can associate submissions, and readers may infer identity from details in the message or from changes after blocking. The public feed is not end-to-end encrypted.
