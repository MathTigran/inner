# Anonymous discussions

From Backend, use Python 3.11+ and install requirements.txt in a virtual environment. Start the standalone service with

```sh
umask 077
export COMMUNITY_DB=/absolute/path/to/community.sqlite
uvicorn app.community:app --host 127.0.0.1 --port 8080 --no-access-log
```

The parent directory must exist and be writable. Use a persistent volume for SQLite. Forward HTTPS traffic to this loopback service through a reverse proxy, limit request bodies to 32 KiB and disable request and access logging there. Configure Uvicorn to trust forwarded client addresses only from that proxy. Each address can make 12 successful submissions or reports per minute. SQLite stores a keyed digest of the address for rate limiting, with expired counters purged on the next write. Journal data and AI credentials are outside this service.

GET /posts serves the newest 100 discussions. GET /posts/{id}/replies returns the most recent 200 replies in reading order. POST to either path with a JSON text field of up to 2,000 characters and optional intent set to discussion. An optional random X-Owner-Key header at creation allows DELETE /posts/{id} with the same key. Deleting a thread removes its replies. Include the ownership key when listing posts or replies to receive owned=true for messages from that installation. Responses expose no public author identifier.

Reports sent to POST /posts/{id}/report enter a private moderation queue. A designated operator should review it regularly. Open the database with `sqlite3 "$COMMUNITY_DB"` and run

```sql
SELECT m.id, m.parent, m.text FROM reports r JOIN messages m ON m.id=r.id;
```

To remove a confirmed violation, enable foreign keys and delete the message by its reviewed ID. To dismiss a report, remove its row from reports. Substitute the selected UUID inside the quotes.

```sql
PRAGMA foreign_keys=ON;
DELETE FROM messages WHERE id='reviewed-uuid';
-- For a dismissed report instead:
DELETE FROM reports WHERE id='reviewed-uuid';
```
