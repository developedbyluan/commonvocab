```txt
npm install
npm run dev
```

```txt
npm run deploy
```

[For generating/synchronizing types based on your Worker configuration run](https://developers.cloudflare.com/workers/wrangler/commands/#types):

```txt
npm run cf-typegen
```

Pass the `CloudflareBindings` as generics when instantiating `Hono`:

```ts
// src/index.ts
const app = new Hono<{ Bindings: CloudflareBindings }>();
```

# THIS PROJECT'S DOCUMENTATION

## 1. deploy `bun run deploy`

Project address

```
https://commonvocab.developedbyluan.workers.dev
Current Version ID: 9236b200-0f39-4c7d-a061-c58518e171d3
```

## 2. INSERT A NEW ENTRY/VOCAB (local dev)

- Method: POST
- Endpoint: http://localhost:8787/entries
- Body -> JSON:

```json
{
  "input_text": "it was worth it",
  "definition": "the cost was justified",
  "media_id": "1",
  "sentence_id": "1",
  "start_index": 5,
  "end_index": 20
}
```

## 3. REQUEST AN ENTRY/VOCAB using 4 INPUTS and Insomnia (local dev)

In Insomnia this is a GET with four query parameters. Leave the body empty.

The handler reads `media_id`, `sentence_id`, `start_index`, and `end_index` from the URL, not from JSON.

i. Start the local Worker with `bun run dev` so `http://localhost:8787` is running.
ii. In Insomnia, create a request and set the method to **GET**.
iii. Set the URL to `http://localhost:8787/entries/lookup`.
iv. Open the **Query** tab and add these four rows:

| Name          | Value |
| ------------- | ----- |
| `media_id`    | `1`   |
| `sentence_id` | `1`   |
| `start_index` | `5`   |
| `end_index`   | `20`  |

Insomnia turns that into:

```text
http://localhost:8787/entries/lookup?media_id=1&sentence_id=1&start_index=5&end_index=20
```

v. Send the request. You do not need an authorization header or a `Content-Type` header, because there is no body.

A match returns **200** and:

```json
{
  "input_text": "it was worth it",
  "definition": "the cost was justified",
  "media_id": "1",
  "sentence_id": "1",
  "start_index": 5,
  "end_index": 20
}
```

That row has to exist already. Create it first with a **POST** to `http://localhost:8787/entries`, body type **JSON**, and the same four fields plus `input_text` and `definition`. A span that was never saved returns **404** with `{ "error": "entry not found" }`. A missing query parameter returns **400**.

## 4. ADD A NEW COLUMN

Adding a column means a new D1 migration, then applying it to the database this Worker already uses. I’ll check the current `entries` schema so the steps match this project.

Add the column in a new migration file. Leave `migrations/0001_create_entries.sql` as it is. Wrangler has already applied that file to your local database and to the remote `commonvocab` database, and it will not run an edited copy again.

### i. Create the next migration

Add `migrations/0002_add_part_of_speech.sql`. The `0002_` prefix is the version, and it must be higher than `0001`. Replace `part_of_speech` with the column you actually want.

```sql
ALTER TABLE entries ADD COLUMN part_of_speech TEXT NOT NULL DEFAULT '';
```

`ALTER TABLE` changes the table that already has rows. A new `NOT NULL` column needs a `DEFAULT`, because every existing row has to receive a value. A column that can be empty is simpler:

```sql
ALTER TABLE entries ADD COLUMN part_of_speech TEXT;
```

`TEXT` stores a string. Use `INTEGER` for a whole number. You can also add an index in the same file when you will look rows up by that column:

```sql
CREATE INDEX idx_entries_part_of_speech ON entries (part_of_speech);
```

### ii. Apply it to both databases

From the project folder, update the database used by `bun run dev`:

```bash
npx wrangler d1 migrations apply commonvocab --local
```

Then update the database behind the deployed Worker:

```bash
npx wrangler d1 migrations apply commonvocab --remote
```

Wrangler asks you to confirm the remote one. After either command, `0002_add_part_of_speech.sql` is recorded in the `d1_migrations` table, so the next apply skips it.

### iii. TEACH THE WORKER ABOUT THE NEW COLUMN

The routes name their columns in `src/entries.ts`. A new database column stays hidden until those lists include it.

Add the field to the `Entry` type, then add the column name to both `COLUMNS` and `PUBLIC_COLUMNS`. On create and update, add it to the `INSERT` and `UPDATE` statements, to the `.bind(...)` calls, and to `parseEntry` so a JSON body can send it.

## 6. [UPDATE] INSERT A NEW ENTRY/VOCAB (local dev)

- Method: POST
- Endpoint: http://localhost:8787/entries
- Body -> JSON:

```json
{
  "input_text": "worth",
  "definition": "having a particular value, especially in money",
  "media_id": "1",
  "sentence_id": "2",
  "start_index": 15,
  "end_index": 21,
  "part_of_speech": "adjective" // new column
}
```

## 7. [UPDATE] INSERT A NEW ENTRY/VOCAB (local dev) after adding STATUS column

- Method: POST
- Endpoint: http://localhost:8787/entries
- Body -> JSON:

```json
{
  "input_text": "worth",
  "definition": "having a particular value, especially in money",
  "media_id": "1",
  "sentence_id": "2",
  "start_index": 15,
  "end_index": 21,
  "part_of_speech": "adjective",
  "status": "editorpicked | pending | approved | aigenerated" // new column
}
```

## 8. MODIFY VALUE OF THE COLUMN `DEFINITION`

Modify the value's data structure of column `definition` to the one below:

```
{
"vietnamese": "nó đáng lắm"
"english": "it was worth it"
}
```

---

The `definition` field is a single string today. I’ll check how it is stored and validated so the object shape fits this table.

Keep the `definition` column as `TEXT`. D1 stores the object as a JSON string, and the Worker turns that string back into the object before it responds.

The request body uses a real JSON object, with a comma between the two fields:

```json
{
  "vietnamese": "nó đáng lắm",
  "english": "it was worth it"
}
```

### i. Change the type

In `src/entries.ts`, replace `definition: string` with:

```ts
type Definition = {
  vietnamese: string;
  english: string;
};
```

Then `Entry` uses `definition: Definition`.

### ii. Accept that object in `parseEntry`

`requiredText(body.definition, ...)` rejects an object. Replace that check with a function that reads both fields:

```ts
function requiredDefinition(value: unknown): Definition | FieldError {
  if (value === null || typeof value !== "object" || Array.isArray(value)) {
    return { error: "definition must be an object" };
  }
  const body = value as Record<string, unknown>;
  const vietnamese = requiredText(
    body.vietnamese,
    "definition.vietnamese",
    true,
  );
  if (isFieldError(vietnamese)) return vietnamese;
  const english = requiredText(body.english, "definition.english", true);
  if (isFieldError(english)) return english;
  return { vietnamese, english };
}
```

`parseEntry` then stores that object on `definition`.

### iii. Save a string, return an object

D1 gives `definition` back as text. Bind the stored form in the `INSERT` and `UPDATE` calls:

```ts
JSON.stringify(input.definition);
```

After every `SELECT`, `INSERT ... RETURNING`, `UPDATE ... RETURNING`, and `DELETE ... RETURNING`, parse it before `c.json`:

```ts
function withDefinition(row: Entry & { definition: string }): Entry {
  return { ...row, definition: JSON.parse(row.definition) as Definition };
}
```

A saved row then responds as:

```json
"definition": { "vietnamese": "nó đáng lắm", "english": "it was worth it" }
```

### iv. Convert the rows you already have

The current values are plain sentences, such as `"the cost was justified"`. Add `migrations/0004_definition_json.sql` and apply it locally and remotely:

```sql
-- json_extract raises "malformed JSON" on the older plain-text definitions.
-- json_valid returns 0 for those rows and leaves existing JSON objects unchanged.
UPDATE entries
SET definition = json_object('vietnamese', '', 'english', definition)
WHERE json_valid(definition) = 0;
```

That puts the old sentence in `english` and leaves `vietnamese` empty. Fill in the Vietnamese text with a later `PUT`. The `PUT` body must include both strings, because `requiredDefinition` rejects an empty one.

## 9. [UPDATE] INSERT A NEW ENTRY/VOCAB (local dev) after modifying DEFINITION column's data structure

```json
{
  "input_text": "it was worth it",
  "definition": {
    "vietnamese": "nó đáng lắm",
    "english": "it was worth it"
  },
  "media_id": "1",
  "sentence_id": "1",
  "start_index": 5,
  "end_index": 20,
  "part_of_speech": "phrase",
  "status": "pending"
}
```

## 10. INSERT A NEW ENTRY/VOCAB AFTER ADDING NEW COLUMN `usage`

An example:

- Method: POST
- Endpoint: http://localhost:8787/entries
- Body -> JSON:

```json
{
  "input_text": "it was worth it",
  "definition": {
    "vietnamese": "nó đáng lắm",
    "english": "it was worth it"
  },
  "media_id": "1",
  "sentence_id": "1",
  "start_index": 5,
  "end_index": 20,
  "part_of_speech": "phrase",
  "status": "pending",
  "usage": [
    {
      "id": 0,
      "image": { "url": "", "alt": "" },
      "text": { "english": "", "vietnamese": "" },
      "note": { "english": "", "vietnamese": "" }
    }
  ]
}
```

## 11. INSERT A NEW ENTRY/VOCAB AFTER ADDING NEW COLUMN `user_id`

Below is an example:

```json
{
  "input_text": "it was worth it",
  "definition": {
    "vietnamese": "nó đáng lắm",
    "english": "it was worth it"
  },
  "media_id": "1",
  "sentence_id": "1",
  "start_index": 5,
  "end_index": 20,
  "part_of_speech": "phrase",
  "status": "pending",
  "usage": [
    {
      "id": 0,
      "image": { "url": "", "alt": "" },
      "text": { "english": "", "vietnamese": "" },
      "note": { "english": "", "vietnamese": "" }
    }
  ],
  "user_id": "user_3JfBd7NGG2fv7pUKpN3vL2s2wBG"
}
```

## 12. REQUIRE `user_id` when requesting `entries/lookup`

This change is needed because now an unknown lookup will be stored with placeholders for unknown information while still returning 404 to users.

- METHOD: GET
- ENDPOINT: `http://localhost:8787/entries/lookup`
- QUERY PARAMS:
  - media_id
  - sentence_id
  - start_index
  - end_index
  - input_text
  - user_id // new param added

## 13. [UPDATE] INSERT A NEW ENTRY/VOCAB (local dev) after adding a new column `subtitles`

Here's an example:

```json
{
  "input_text": "it was worth it",
  "definition": {
    "vietnamese": "nó đáng lắm",
    "english": "it was worth it"
  },
  "media_id": "1",
  "sentence_id": "1",
  "start_index": 5,
  "end_index": 20,
  "part_of_speech": "phrase",
  "status": "pending",
  "usage": [
    {
      "id": 0,
      "image": { "url": "", "alt": "" },
      "text": { "english": "", "vietnamese": "" },
      "note": { "english": "", "vietnamese": "" }
    }
  ],
  "user_id": "user_3JfBd7NGG2fv7pUKpN3vL2s2wBG",
  "subtitles": [
    {
      "id": 1,
      "target": "When someone is well-behaved,",
      "mine": "Khi ai đó cư xử đúng mực,",
      "ipa": "wɛn ˈsʌmwʌn ɪz ˌwɛl bɪˈheɪvd",
      "start": 0.0,
      "end": 0.0,
      "speaker": "Narrator:"
    },
    {
      "id": 2,
      "target": "it means they act in a polite, proper, and acceptable way,",
      "mine": "điều đó có nghĩa là họ cư xử một cách lịch sự, đúng đắn và phù hợp,",
      "ipa": "ɪt minz ðeɪ ækt ɪn ə pəˈlaɪt ˈprɑpɚ ænd əkˈsɛptəbəl weɪ",
      "start": 0.0,
      "end": 0.0,
      "speaker": "Narrator:"
    },
    {
      "id": 3,
      "target": "often following rules and showing good manners.",
      "mine": "thường tuân thủ các quy tắc và thể hiện phép lịch sự.",
      "ipa": "ˈɔfən ˈfɑloʊɪŋ rulz ænd ˈʃoʊɪŋ ɡʊd ˈmænɚz",
      "start": 0.0,
      "end": 0.0,
      "speaker": "Narrator:"
    }
  ]
}
```

## 14. [UPDATE] INSERT A NEW ENTRY/VOCAB (local dev) after adding a new column `phonetic`

Here's an example:

```json
{
  "input_text": "walt in",
  "definition": {
    "vietnamese": "nó đáng lắm",
    "english": "enter the room without permission"
  },
  "media_id": "11",
  "sentence_id": "1",
  "start_index": 5,
  "end_index": 20,
  "part_of_speech": "phrase",
  "status": "editorpicked",
  "usage": [
    {
      "id": 0,
      "image": { "url": "", "alt": "" },
      "text": { "english": "", "vietnamese": "" },
      "note": { "english": "", "vietnamese": "" }
    }
  ],
  "user_id": "user_3JfBd7NGG2fv7pUKpN3vL2s2wBG",
  "subtitles": [
    {
      "id": 1,
      "target": "When someone is well-behaved,",
      "mine": "Khi ai đó cư xử đúng mực,",
      "ipa": "wɛn ˈsʌmwʌn ɪz ˌwɛl bɪˈheɪvd",
      "start": 0.0,
      "end": 0.0,
      "speaker": "Narrator:"
    },
    {
      "id": 2,
      "target": "it means they act in a polite, proper, and acceptable way,",
      "mine": "điều đó có nghĩa là họ cư xử một cách lịch sự, đúng đắn và phù hợp,",
      "ipa": "ɪt minz ðeɪ ækt ɪn ə pəˈlaɪt ˈprɑpɚ ænd əkˈsɛptəbəl weɪ",
      "start": 0.0,
      "end": 0.0,
      "speaker": "Narrator:"
    },
    {
      "id": 3,
      "target": "often following rules and showing good manners.",
      "mine": "thường tuân thủ các quy tắc và thể hiện phép lịch sự.",
      "ipa": "ˈɔfən ˈfɑloʊɪŋ rulz ænd ˈʃoʊɪŋ ɡʊd ˈmænɚz",
      "start": 0.0,
      "end": 0.0,
      "speaker": "Narrator:"
    }
  ],
  "phonetic": "waltz in"
}
```

## 15. [UPDATE] INSERT A NEW ENTRY/VOCAB (local dev) after modifying column `usage`

Here's an example:

```json
{
  "input_text": "walt in",
  "definition": {
    "vietnamese": "nó đáng lắm",
    "english": "enter the room without permission"
  },
  "media_id": "111",
  "sentence_id": "11",
  "start_index": 50,
  "end_index": 200,
  "part_of_speech": "phrase",
  "status": "editorpicked",
  "usage": [
    {
      "id": 0,
      "image": { "url": "", "alt": "" },
      "text": { "english": "", "vietnamese": "", "start": 0, "end": 0 },
      "note": { "english": "", "vietnamese": "", "start": 0, "end": 0 }
    }
  ],
  "user_id": "user_3JfBd7NGG2fv7pUKpN3vL2s2wBG",
  "subtitles": [
    {
      "id": 1,
      "target": "When someone is well-behaved,",
      "mine": "Khi ai đó cư xử đúng mực,",
      "ipa": "wɛn ˈsʌmwʌn ɪz ˌwɛl bɪˈheɪvd",
      "start": 0.0,
      "end": 0.0,
      "speaker": "Narrator:"
    },
    {
      "id": 2,
      "target": "it means they act in a polite, proper, and acceptable way,",
      "mine": "điều đó có nghĩa là họ cư xử một cách lịch sự, đúng đắn và phù hợp,",
      "ipa": "ɪt minz ðeɪ ækt ɪn ə pəˈlaɪt ˈprɑpɚ ænd əkˈsɛptəbəl weɪ",
      "start": 0.0,
      "end": 0.0,
      "speaker": "Narrator:"
    },
    {
      "id": 3,
      "target": "often following rules and showing good manners.",
      "mine": "thường tuân thủ các quy tắc và thể hiện phép lịch sự.",
      "ipa": "ˈɔfən ˈfɑloʊɪŋ rulz ænd ˈʃoʊɪŋ ɡʊd ˈmænɚz",
      "start": 0.0,
      "end": 0.0,
      "speaker": "Narrator:"
    }
  ],
  "phonetic": "waltz in"
}
```

## 16. DEPLOY THE WORKER

Respond in command line:

```bash
developedbyluan@Trans-Mac-mini commonvocab % bun run deploy
$ wrangler deploy --minify

 ⛅️ wrangler 4.152.0
────────────────────
Total Upload: 32.79 KiB / gzip: 11.46 KiB
Worker Startup Time: 2 ms
Your Worker has access to the following bindings:
Binding                                    Resource
env.DB (commonvocab)                       D1 Database
env.LOOKUP_LIMITER (10 requests/60s)       Rate Limit
env.ENTRIES_LIMITER (30 requests/60s)      Rate Limit

Uploaded commonvocab (3.52 sec)
Deployed commonvocab triggers (0.75 sec)
  https://commonvocab.developedbyluan.workers.dev
Current Version ID: 6ab46528-bfab-4332-9ba2-6803d421588e
```

## 17. SEND A POST REQUEST to `/entries/lookup (local dev)

1. In Insomnia, create a request and set the method to POST.
2. Set the URL to http://localhost:8787/entries/lookup.
3. Open Body, choose JSON, and paste:

{
"input_text": "harbor",
"media_id": "media-1",
"sentence_id": "1",
"start_index": 0,
"end_index": 6,
"user_id": "user_demo"
}

## 18. DEPLOY THE WORKER with AI FEATURE

```bash
developedbyluan@Trans-Mac-mini commonvocab % npx wrangler secret put OPENAI_API_KEY

 ⛅️ wrangler 4.152.0
────────────────────
✔ Enter a secret value: … ********************************************************************************************************************************************************************
🌀 Creating the secret for the Worker "commonvocab"
✨ Success! Uploaded secret OPENAI_API_KEY
developedbyluan@Trans-Mac-mini commonvocab %
developedbyluan@Trans-Mac-mini commonvocab % bun run deploy
$ wrangler deploy --minify

 ⛅️ wrangler 4.152.0
────────────────────
Total Upload: 36.74 KiB / gzip: 12.36 KiB
Worker Startup Time: 2 ms
Your Worker has access to the following bindings:
Binding                                    Resource
env.DB (commonvocab)                       D1 Database
env.LOOKUP_LIMITER (10 requests/60s)       Rate Limit
env.ENTRIES_LIMITER (30 requests/60s)      Rate Limit

Uploaded commonvocab (3.57 sec)
Deployed commonvocab triggers (0.95 sec)
  https://commonvocab.developedbyluan.workers.dev
Current Version ID: 36d9d5e6-d359-4b51-b175-f09093c8cff4
```

## 19. SEND A POST REQUEST to `/entries/lookup (local dev) with BASIC AUTH

1. In Insomnia, create a request and set the method to POST.
2. Set the URL to http://localhost:8787/entries/lookup.
3. Open Body, choose JSON, and paste:

```json
{
  "input_text": "Treat or trick!",
  "media_id": "186",
  "sentence_id": "10",
  "start_index": 10,
  "end_index": 28,
  "user_id": "user_demo"
}
```

4. Open the request’s Auth tab, choose Basic, and use:

- Username: \*\*\*\*
- Password: 9cIaou4laZZcB6-hvcl7CdFa
  (look at the `.env` file to see the real confidential)

## 20. DEPLOY THE WORKER WITH BASIC AUTH FEATURE

```bash
developedbyluan@Trans-Mac-mini commonvocab % npx wrangler secret put BASIC_AUTH_USERNAME
 ⛅️ wrangler 4.152.0
────────────────────
✔ Enter a secret value: … ******
🌀 Creating the secret for the Worker "commonvocab"
✨ Success! Uploaded secret BASIC_AUTH_USERNAME
developedbyluan@Trans-Mac-mini commonvocab % npx wrangler secret put BASIC_AUTH_PASSWORD

 ⛅️ wrangler 4.152.0
────────────────────
✔ Enter a secret value: … ************************
🌀 Creating the secret for the Worker "commonvocab"
✨ Success! Uploaded secret BASIC_AUTH_PASSWORD

developedbyluan@Trans-Mac-mini commonvocab % bun run deploy
$ wrangler deploy --minify

 ⛅️ wrangler 4.152.0
────────────────────
Total Upload: 37.30 KiB / gzip: 12.63 KiB
Worker Startup Time: 2 ms
Your Worker has access to the following bindings:
Binding                                    Resource
env.DB (commonvocab)                       D1 Database
env.LOOKUP_LIMITER (10 requests/60s)       Rate Limit
env.ENTRIES_LIMITER (30 requests/60s)      Rate Limit

Uploaded commonvocab (2.97 sec)
Deployed commonvocab triggers (0.67 sec)
  https://commonvocab.developedbyluan.workers.dev
Current Version ID: f802b1fd-e6aa-4bf0-89da-835e48edac8d
```

## 21. SEND A POST REQUEST to `/entries/lookup (local dev) required context fileds
```json
{
  "input_text": "bat",
  "media_id": "888",
  "sentence_id": "1",
  "start_index": 14,
  "end_index": 17,
  "user_id": "user_demo",
	"previous": "The bases were loaded.",
	"current": "He swung the bat and hit a home run.",
	"next": "The crowd cheered."
}
```

## 22. CHAT API

Chat tables live in the same `commonvocab` D1 database. Every `/users`, `/messages`, and `/replies` route uses the same Basic auth username and password as `POST /entries/lookup`.

The acting person is `user_id` in the JSON body, or the `user_id` query parameter on DELETE and on reads. That id must start with `user_`. Edit and delete succeed for the author, or for the user whose id matches `CHAT_OWNER_USER_ID`.

`POST /users` requires `{ id, display_name, role }`. `role` must be `standard`, `premium`, `vip`, or `vvip`. Only the chat owner can change a user’s role on `PUT /users/:id`. Omit `role` on that PUT and the stored role stays.

`GET /messages`, `GET /messages/:id`, `GET /messages/:id/replies`, `GET /messages/:id/likes`, and `GET /replies/:id` require `?user_id=`. The user must already exist.

`allowed_roles` is an optional array on a message: `standard`, `premium`, `vip`, and `vvip`. Omit on create stores `["standard"]`. Only the chat owner can set it on create, on PUT, or with `PATCH /messages/:id` `{ user_id, allowed_roles }`. A non-owner who sends a different list gets 403. The role gate applies only when `secret` is false. On `GET /messages`, a public message whose `allowed_roles` does not include the viewer’s role still appears, but is redacted: `body` is the first 40 characters plus `…` when longer, each link keeps only `id` and `text`, and `media_id` / `sentence_id` are `null`. The chat owner always gets the full public message. Full access (unredacted body and links, real media/sentence ids) is still required for `GET /messages/:id`, replies, and likes; without a matching role those routes return 404. Authors do not bypass the list on public messages. `[]` means only the chat owner gets full access to a public message; other viewers still see the redacted list row. A secret message ignores `allowed_roles` and stays visible only to its author and the chat owner.

`links` is an optional array on creating or editing a message. Each item has `id`, `text`, `url`, and `note`. Omitted on create stores `[]`. Omitted on edit leaves the current list. `url` must start with `http://` or `https://`. Replies do not have links.

`tags` is an optional array of names on creating or editing a message. The chat owner creates the allowed names with `POST /tags` `{ user_id, name }`. `GET /tags?user_id=` lists them. `DELETE /tags/:id?user_id=` removes a name and detaches it from messages. Only the owner can create or delete a tag. A message can have at most 10 tags, and each name must already be in the catalog. Omit `tags` on create and the message has none. Omit `tags` on edit and the current tags stay. Sending `tags` replaces the list.

Filter the list with `GET /messages?user_id=&tags=grammar,vocab`. A message matches when it has any of those tags. Omit `tags` and the list is not filtered by tag. Optional filters `author_id`, `media_id`, and `sentence_id` narrow the list further and combine with AND. `author_id` must start with `user_` and matches the message author. `media_id` and `sentence_id` are integers ≥ 0. An unknown `author_id` returns an empty list. `limit` defaults to 50, with a maximum of 100, and `offset` defaults to 0.

Each message has `last_reply_at`: the `created_at` of its newest reply in Unix seconds, counting every reply (secret ones included), or `null` when it has none. It moves back if the newest reply is deleted. It's on every list form and on `GET /messages/:id`.

`pinned` is an optional boolean and `pin_rank` is an optional integer of 1 or more. Only the chat owner can set them. `1` is more important than `2`. Unpinning sets `pin_rank` to `null`. Omitting both fields on a PUT leaves the current pin.

`pinned_range` is an optional object `{ "start": number, "end": number }` of unix seconds for the client. Only the chat owner can set it. Both values must be integers ≥ 0 with `start <= end`. Omit on create stores `null`. Omit on PUT leaves the current value. Send `null` to clear it. It is independent of `pinned` and `pin_rank`.

`status_code` is an optional integer from `0` to `9`. Only the chat owner can set it. Omit on create stores `null`. Omit on PUT leaves the current value. Send `null` to clear it.

`media_id` and `sentence_id` are optional integers ≥ 0 on creating or editing a message. The author or the chat owner can set them. Omit on create stores `null` for each. Omit on PUT leaves the current value. Send `null` to clear. Either field may be set alone. They are independent integers with no foreign key to entries.

`GET /messages` stays newest first. Load the pins directly with `GET /messages?user_id=&pinned=true`. Any existing user can call it. The rows are pinned messages that person can see, ordered by `pin_rank`, and `limit` and `offset` still apply. `pinned=false` is rejected. A secret pin stays visible only to its author and the chat owner.

Add `include=replies` to that call (`GET /messages?user_id=&pinned=true&include=replies`) to get each pin with a `replies` array, oldest first, using the same reply visibility as `GET /messages/:id`. A pin the caller sees only in part gets `replies: []`. `include` requires `pinned=true`, and any value other than `replies` is rejected.

Change only the pin, roles, range, or status with `PATCH /messages/:id`. The body accepts `user_id` plus at least one of `pinned`, `pin_rank`, `allowed_roles`, `pinned_range`, or `status_code`. `body`, `secret`, `links`, `tags`, `media_id`, and `sentence_id` are rejected. The message text stays as stored.

`secret` is an optional boolean on creating or editing a message or reply. Omitted on create means public. Omitted on edit leaves the current value. A secret message is visible to its author and the chat owner. A secret reply is visible to its author, the parent message’s author, and the chat owner. Other callers do not see it in lists, and a direct fetch returns 404. Only someone with full access to a message can reply to it or like it.

Remove one like with `DELETE /messages/:id/likes/:userId?user_id=`. `:userId` is the person who liked the message. `user_id` is who is asking, and must be that person or the owner. The message must be one that person can see.

Local development reads that id from `.dev.vars`:

```
CHAT_OWNER_USER_ID=user_owner
```

Create that user with `POST /users` before owner edits will succeed. Set the deployed value without writing it into `wrangler.jsonc`:

```bash
npx wrangler secret put CHAT_OWNER_USER_ID
```

Apply the chat migration locally before calling the routes:

```bash
npx wrangler d1 migrations apply commonvocab --local
```

The remote database is updated separately, after you confirm it:

```bash
npx wrangler d1 migrations apply commonvocab --remote
```
## 23. PUSH NOTIFICATIONS FOR NEW PINNED MESSAGES

The Practice Offline app registers each phone's Expo push token, and the worker sends a "New event" push through Expo when a message becomes pinned. The full write-up is in `docs/push_notifications.md`.

**Notifications are off unless the `PUSH_NOTIFICATIONS_ENABLED` secret is `true`.** While off, pinning and `/push-tokens` work as usual, but nothing is sent to phones. Turn it on (takes effect right away, no code deploy):

```bash
npx wrangler secret put PUSH_NOTIFICATIONS_ENABLED   # enter: true
```

Turn it off again with `npx wrangler secret delete PUSH_NOTIFICATIONS_ENABLED`.

`POST /push-tokens` `{ user_id, token, provider: "expo", platform: "android" | "ios" }` registers a phone. A token that already exists moves to the new `user_id`. `DELETE /push-tokens?token=&user_id=` removes it, and returns 404 when nothing matches. Both use the chat Basic auth.

Tokens registered with `provider: "fcm"` are sent straight to Firebase through the FCM HTTP v1 API, with the same title, body and data (`type: "new-pinned"`, `messageId` as a string, because FCM data values are strings) on the `new-events` channel. The worker reads the Firebase service account JSON from the `FIREBASE_SERVICE_ACCOUNT` secret. Without it, FCM tokens are skipped and a warning is logged. Tokens FCM reports as `UNREGISTERED` are deleted.

```bash
npx wrangler secret put FIREBASE_SERVICE_ACCOUNT < path/to/service-account.json
```

Apply the migration (`0021_create_push_tokens.sql`) locally, then remotely after you confirm it:

```bash
npx wrangler d1 migrations apply commonvocab --local
npx wrangler d1 migrations apply commonvocab --remote
```
