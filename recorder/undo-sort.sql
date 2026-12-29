-- Puts contacts and messages back as they were before the chats were sorted again. Answers you gave since then are lost.
-- Quit Mycelium, copy captures.db, install the version from before the new rules, run this, and open that version:
--   sqlite3 -bail ~/"Library/Application Support/Recorder/captures.db" < undo-sort.sql
-- It changes nothing if there is no copy. Moments, pictures and settings are not touched.
BEGIN IMMEDIATE;
DELETE FROM messages WHERE EXISTS (SELECT 1 FROM old_progress);
DELETE FROM accounts WHERE EXISTS (SELECT 1 FROM old_progress);
INSERT INTO accounts (id, data) SELECT id, data FROM old_accounts;
INSERT INTO messages (id, account, mark, data) SELECT id, account, mark, data FROM old_messages;
INSERT OR REPLACE INTO progress (id, data) SELECT id, data FROM old_progress;
DELETE FROM old_accounts;
DELETE FROM old_messages;
DELETE FROM old_progress;
COMMIT;
