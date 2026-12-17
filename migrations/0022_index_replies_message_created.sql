-- Lets MAX(created_at) per message (last_reply_at on messages) read straight from the index.
CREATE INDEX idx_replies_message_id_created_at ON replies (message_id, created_at);
