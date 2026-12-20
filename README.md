# gatylnia_bot

A Telegram bot for a small group of friends. It lives in a few group chats,
answers in Ukrainian, keeps score of in-jokes, rates the music people share,
and collects notes on the band's demo tracks.

It's a Rails 8.1 app with no UI: Telegram posts updates to a webhook, a
background job decides what to do with each one, and the bot answers through
the Bot API.

## What it does

Each chat has a **mode**, plus two features that can be switched on or off.

| | What it is |
|---|---|
| `звичайний` (default) | Canned replies, points ("жмихкоїни", see below), rock-paper-scissors, coffee / push-up / "gato" stats, and AI replies (`gpt-5.4-mini`) when someone talks to the bot |
| `бухгалтер` (accountant) | Points only (see below), `@<bot> баланс`, and removal requests |
| `тихий` (quiet) | Silent; answers commands only |
| **Камертон** | Music reviews: share a `music.youtube.com`, `music.apple.com` or `open.spotify.com` song or album link, reply to it with a review (as text, a voice message or a video note; it counts as a score only when you write one from 1 to 10, like `8` or `7/10`), and get tops, stats, taste matches, achievements and a daily 09:00 reminder about unrated releases. `@<bot> оцінки [альбоми|пісні] <artist>` lists every rated release (or only albums or songs) by an artist matching that text (any case, part of the name works) with its year and average, up to 90 releases in at most three messages of 30 (`мої оцінки …` shows only your own scores); `@<bot> що переслухати [альбоми|пісні] [genre or artist]` (or `шо`) lists 10 random releases you scored 8–10, best first, optionally only a Discogs genre/style or an artist containing that text (`шо переслухати coltrane`); `@<bot> артисти` ranks artists with 2+ rated releases by average; `@<bot> суперечливі` lists the releases whose scores differ most (3+ scores); `@<bot> статистика` gives the chat's totals (releases, scores, average, busiest month); `@<bot> що послухати [альбоми|пісні] [genre or artist] [@nick]` lists what you (or someone) haven't rated yet, optionally only a Discogs genre/style or an artist containing that text (`шо послухати coltrane`); `@<bot> пропусти` (or `пропускаю`, `скіпаю`, `скіп`, `пропуск`, `skip`) in reply to a release drops it from that list and the reminders, 5 times a calendar month (unused skips don't carry over). A release only in a ratings import has no message to reply to: re-share it, then skip that share (the re-share also puts it in everyone else's list). Release metadata comes from YouTube oEmbed, the iTunes Lookup API, the public Spotify page (no API, best-effort) and Discogs; the same release shared from different platforms is one release. Once a release is resolved, the bot looks for it on the other platforms (Apple Music via iTunes Search; Spotify and YouTube Music only for albums, via MusicBrainz) and keeps the links it finds, so sharing one of them later lands on the same release. The bot's reply to a share names the release at once, with a second line linking it on YouTube Music · Apple Music · Spotify (whichever are known); links found after the reply are added to it by an edit |
| **Замітки** | Notes on demo audio: post an mp3/wav/flac, and replies to it are saved as notes on that version of the track |

### Жмихкоїни

The chat's points. Reply to someone's message with a signed number to give
(`+200`) or take (`-100`) that many, with the message quoted as the reason (its
first 100 characters); a bare `100` is just a message. Each
member can give or take 500 in total per chat per day (Kyiv time), so `+300`
and `-200` use it all up, and a bigger number gives (or takes) only what's left
and says so; `@<bot> мій ліміт` (or `ліміт`) shows what's left of yours.
`@<bot> баланс` shows everyone's balance, and every Monday at 10:00 the bot
posts the past week's summary: each member's change, the week's top earner
("жмихкоїн тижня") and the most generous giver.

A pseudonym costs 500: `@<bot> псевдонім Сер Гатило` (up to 32 characters,
unique in the chat whatever the case) makes the bot call you that in every
reply in this chat, AI replies included; @mentions stay your Telegram
username. Each change costs 500 again, refused unless the balance covers it;
`@<bot> мій псевдонім` shows it and `@<bot> прибери псевдонім` (or `видали`)
removes it for free. Default and accountant modes.

In default mode they're also earned and spent:

| | жмихкоїни |
|---|---|
| Coffee (text or video note) | 1st cup of the day +25, 2nd +10, 3rd 0 (the bot says "хвате на сьогодні"), from the 4th −25; removing a coffee takes its reward back |
| Push-up set | +100 for each of the first 3 sets a day |
| Rock-paper-scissors | ±10 |
| `@<bot> пошли @нік` | −100; refused unless the balance covers it |
| `@<bot> образь когось` / `образь @нік` (AI roast) | −150, only if the AI delivers (a username nobody here has still costs it); refused unless the balance covers it |
| `@<bot> анекдот [про …]` (AI anecdote) | −50, only if the AI delivers; may take the balance below zero |

Video notes are transcribed with `gpt-4o-mini-transcribe` and classified from extracted frames,
so production needs `ffmpeg`.

The full command list lives in the bot itself: send `@<bot> рятуй` (or
`@<bot> help`) in a chat. It's generated by
[`Response::Help`](app/services/response/help.rb) from the chat's current mode
and features, and a spec keeps it in sync with the commands.

## How an update flows

```
Telegram ──POST /telegram/webhook──▶ TelegramController
                                       │ checks X-Telegram-Bot-Api-Secret-Token
                                       ▼
                            TelegramUpdates::Ingest
                                       │ INSERT … ON CONFLICT (update_id) DO NOTHING
                                       │ enqueue ProcessTelegramUpdateJob, respond 200
                                       ▼
                            ProcessTelegramUpdateJob
                                       │ claims the row (one UPDATE), runs in a transaction
                                       ▼
                            TelegramUpdates::Dispatcher
                                       │ group chats only; reactions, migrations, /ping
                                       ▼
                                 MessageHandler
                    Camerton → Notes → Default / Accountant / Quiet handler
```

- **Duplicates are dropped.** `telegram_updates.update_id` is unique. A
  redelivered update that hasn't finished processing is enqueued again, and the
  job's claim decides whether it runs.
- **Jobs are safe to run twice.** The claim is a single conditional `UPDATE`,
  capped at 5 attempts. A run stuck in `processing` for more than 10 minutes
  is treated as dead and can be claimed again. Handler writes roll back if the
  reply fails to send.
- **Retries are selective.** Telegram 429/5xx, network timeouts, OpenAI
  connection or server errors, and deadlocks are retried with backoff. Anything
  else fails the job immediately, and the error is stored in
  `telegram_updates.last_error`.
- **The bot only acts in group chats.** Private messages and posts sent on
  behalf of a chat (anonymous admins, linked channels) are ignored.

Business logic lives in service objects under [`app/services/`](app/services),
not in controllers or model callbacks.

## Stack

- Ruby 3.3.14 (see `.ruby-version`), Rails 8.1, PostgreSQL
- Solid Queue for jobs, run inside Puma in async mode (no separate worker process)
- [`telegram-bot-ruby`](https://github.com/atipugin/telegram-bot-ruby) and the
  [`openai`](https://github.com/openai/openai-ruby) gem
- RSpec, FactoryBot, RuboCop (`rubocop-rails-omakase`), Brakeman, bundler-audit

## Running it locally

Requirements: Ruby 3.3.14, PostgreSQL, `ffmpeg` if you want video notes
to work, and ImageMagick (6 or 7; Heroku's stack has 6) for Camerton's image
cards.

```bash
bundle install
bin/rails db:prepare
bin/rails server
```

Put the variables from [Configuration](#configuration) in a `.env` file at the
root. It's read by `dotenv-rails` in development and test, and git ignores it.
Development connects to `gatylnia_bot_development` as `postgres` with an empty
password. You can override that with `DB_USERNAME`, `DB_PASSWORD` and
`POSTGRES_DB`.

Telegram only delivers updates to a public HTTPS URL, so to talk to a local
server you need a tunnel (ngrok, cloudflared, …). Point
`TELEGRAM_WEBHOOK_URL` at it and register the webhook (see below). In
development, jobs use Active Job's default in-process adapter, so nothing
else needs to run.

## Configuration

| Variable | Required | What it's for |
|---|---|---|
| `TELEGRAM_BOT_API_TOKEN` | yes | Bot token from @BotFather |
| `BOT_USERNAME` | yes | The bot's username, used to spot `@mentions` |
| `TELEGRAM_WEBHOOK_SECRET` | yes | 32–256 chars of `A-Za-z0-9_-`. Telegram sends it with every update, and the controller rejects requests without it (it also returns 401 when the variable isn't set) |
| `TELEGRAM_WEBHOOK_URL` | for webhook tasks | Public URL of `/telegram/webhook` |
| `OPENAI_API_KEY` | yes | AI replies, classifiers, voice and video note transcription |
| `DISCOGS_TOKEN` | no | Raises the Discogs rate limit from 25 to 60 requests a minute |
| `DATABASE_URL` | production | Postgres connection |
| `RAILS_MAX_THREADS` | no | Puma threads (default 3) |

### Registering the webhook

The bot must be an admin in the chat to receive reaction updates.

```bash
bin/rails telegram:configure_webhook   # set the webhook with the secret and allowed update types
bin/rails telegram:reset_webhook       # drop pending updates, then register again
```

## Tests and checks

```bash
bundle exec rspec                         # needs a local Postgres (gatylnia_bot_test)
bin/rubocop
bin/brakeman --no-pager
bin/bundler-audit
```

Specs never reach the network. Telegram is replaced by a fake client
(`spec/support/fake_telegram_client.rb`), and an unstubbed YouTube, iTunes, Spotify, MusicBrainz or Discogs
request raises. The suite is request specs plus model, job and service specs,
with no controller specs.

CI ([`.github/workflows/ci.yml`](.github/workflows/ci.yml)) runs the
security scans, lint and tests on every pull request and on every push to
`main`.

## Deployment

Production runs on Heroku (app `gatylnia`) as a single web dyno.

- **Every green push to `main` deploys automatically.** CI's `deploy` job
  pushes to Heroku's git remote, one deploy at a time.
- **Migrations run in the release phase** (`release:` in [`Procfile`](Procfile)).
- **Jobs run inside the web dyno.** Solid Queue is a Puma plugin in async
  mode, and its threads share one 12-connection pool with Puma. Fork mode used
  to push the 512 MB dyno into R14 memory errors. Async mode doesn't restart a
  supervisor that dies (e.g. when Postgres drops), so
  [`config/initializers/solid_queue.rb`](config/initializers/solid_queue.rb)
  stops Puma when that happens, and Heroku restarts the dyno.
- **The deploy is verified.** [`bin/post-deploy-check`](bin/post-deploy-check)
  confirms that the release succeeded, the Solid Queue worker started, `/up`
  returns 200 and `ffmpeg` runs on a dyno, and that no R10/R14/H10 errors or
  crashes show up afterwards. If any of these fail, the CI run turns red.
- **Scheduled jobs** ([`config/recurring.yml`](config/recurring.yml)): hourly
  cleanup of finished Solid Queue jobs, daily deletion of finished Telegram updates
  older than 30 days at 04:00 UTC, Camerton reminders at 09:00 Kyiv time, and
  Camerton achievements at 09:00 Kyiv time: a daily re-check (streaks end),
  releases shared a week ago (daily), the past week (Mondays) and the past
  month (the 1st).

### Moving to Hetzner (prepared, not live yet)

Production is moving to the Hetzner server (ARM, Hetzner CAX) the bot shares
with the Виставка Дисторшн EPK, deployed with Kamal. Until the cutover, the
Heroku setup above is what runs.

- **Image:** the [`Dockerfile`](Dockerfile) adds ffmpeg and ImageMagick 7.
- **Containers** ([`config/deploy.yml`](config/deploy.yml)): one web container
  (Puma with Solid Queue inside, restarted by Docker if it stops) behind
  kamal-proxy, which serves `gatylnia-bot.vystavka-dystorshn.com` with a
  Let's Encrypt certificate. Postgres 17 runs as a Kamal accessory, reachable
  only on Kamal's Docker network as `gatylnia_bot-db`. Its port isn't published,
  because Docker's published ports bypass the server's firewall.
- **Secrets:** [`.kamal/secrets`](.kamal/secrets) holds no values. It reads
  `POSTGRES_PASSWORD`, `TELEGRAM_BOT_API_TOKEN`, `TELEGRAM_WEBHOOK_SECRET`,
  `BOT_USERNAME`, `OPENAI_API_KEY`, `DISCOGS_TOKEN` and `YEAR_RECAP_OWNER_ID`
  from the environment, plus `config/master.key`. CI gets them from GitHub
  Actions secrets. On the Mac, keep them in a file outside the repo
  (`chmod 600`) and load it before running kamal:

  ```bash
  set -a; source ~/.config/gatylnia_bot/kamal.env; set +a
  ```

  An unset variable would silently become an empty secret, so
  [`.kamal/hooks/pre-build`](.kamal/hooks/pre-build) refuses to build when one
  is missing.
- **First boot:** `bin/kamal accessory boot db`, then `bin/kamal deploy`.
  `bin/kamal console`, `bin/kamal logs` and `bin/kamal dbc` are shortcuts.

### Database backups (Hetzner)

[`server/backup-db`](server/backup-db) dumps the database every night at 03:30
Kyiv time (a systemd timer on the server) and uploads it to a Cloudflare R2
bucket, so a copy survives the server. It checks that the dump reads back
before uploading, and posts to `ALERT_CHAT_ID` through the bot when anything
fails. The bucket's lifecycle rule deletes old dumps.

Install it on the server (as root):

```bash
apt-get install -y rclone
install -m 755 server/backup-db /usr/local/bin/gatylnia-backup-db
install -m 644 server/gatylnia-backup-db.service server/gatylnia-backup-db.timer /etc/systemd/system/
install -m 600 /dev/null /etc/gatylnia-backup-db.env   # then fill in the settings listed in server/backup-db
systemctl daemon-reload && systemctl enable --now gatylnia-backup-db.timer
systemctl start gatylnia-backup-db                     # one run now; journalctl -u gatylnia-backup-db shows it
```

Restoring a dump (stop the app first, so nothing writes meanwhile):

```bash
bin/kamal app stop
docker exec -i gatylnia_bot-db pg_restore --username gatylnia_bot --dbname gatylnia_bot_production \
  --clean --if-exists --no-owner --no-acl < gatylnia.dump    # on the server
bin/kamal app boot
```

## Maintenance tasks

One-off data tasks. They're dry runs unless `DRY_RUN=0`, and each task's
source has a usage example.

| Task | What it does |
|---|---|
| `camerton:import_history` | Import Camerton shares and text reviews from a Telegram HTML export |
| `camerton:import_ratings` | Import one member's scores from a ratings spreadsheet (as JSON) |
| `camerton:discogs_backfill` | Look up Discogs genres, styles and years for releases never checked (imported ones); `RECHECK_UNMATCHED=1` also asks again about those checked with no match |
| `camerton:merge_duplicate_releases` | Merge releases that are the same song or album |
| `camerton:strip_edition_notes` | Drop edition notes such as "(2022 Remaster)" or "(Single Version)" from release titles |
| `gato:import_history` | Rebuild a chat's gato entries for a time range from an HTML export |
| `chats:negate_pre_supergroup_ids` | Fix message numbers from before a group became a supergroup |
