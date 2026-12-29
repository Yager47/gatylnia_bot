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
| **Камертон** | Music reviews: share a `music.youtube.com`, `music.apple.com` or `open.spotify.com` song or album link, reply to it with a review (as text, a voice message or a video note; it counts as a score only when you write one from 1 to 10, like `8` or `7/10`), and get tops, stats, taste matches, achievements and a daily 09:00 reminder about unrated releases. `@<bot> оцінки [альбоми|пісні] <artist>` lists every rated release (or only albums or songs) by an artist matching that text (any case, part of the name works) with its year and average, up to 90 releases in at most three messages of 30 (`мої оцінки …` shows only your own scores); `@<bot> що переслухати [альбоми|пісні] [genre or artist]` (or `шо`) lists 10 random releases you scored 8–10, best first, optionally only a Discogs genre/style or an artist containing that text (`шо переслухати coltrane`); `/menu` or a bare `@<bot>` posts a menu with a button for each Camerton command that takes no arguments (шо послухати, переслухати, мій смак, мої ачівки, топ, дно, статистика, артисти, критики, камертони, суперечливі, жанри, ачівки, вгадай реліз) plus Рятуй for the help; anyone can press, and the answer comes as a new message, as if the presser had typed the command, and the menu is deleted; шо послухати and шо переслухати first turn the menu into a sub-menu (Усе, Пісні, Альбоми, and 🎸 Жанри, a screen with the chat's Discogs genres as buttons, the most releases first, each running the list for that genre; styles and artists are typed, e.g. `шо послухати coltrane`); топ and дно also open a sub-menu (Усе, Пісні, Альбоми, За тиждень, За місяць; one filter per press, so a mix like `топ альбоми за місяць` is still typed); `/menu` (or a bare `@<bot>`) in reply to a release or the bot's reply under it posts a release menu instead: 📊 Оцінки (the release card) and ⏭ Пропусти, each run for the presser as a new message, and, when the release has an artist, 🎤 Артист, which turns the menu into the artist's screen (Усе, Пісні, Альбоми, and 🙋 Мої: усе / пісні / альбоми, i.e. `[мої] оцінки [альбоми|пісні] <artist>`; a pick posts the list and turns the menu back) (a slash command in reply to a release is never taken for a review). The bot's inline mode must stay off in BotFather: with it on, Telegram won't send a typed `@<bot> …` message, since the bot answers no inline queries; `@<bot> артисти` ranks artists with 2+ rated releases by average; `@<bot> суперечливі` lists the releases whose scores differ most (3+ scores); `@<bot> статистика` gives the chat's totals (releases, scores, average, busiest month); `@<bot> що послухати [альбоми|пісні] [genre or artist] [@nick]` lists what you (or someone) haven't rated yet, optionally only a Discogs genre/style or an artist containing that text (`шо послухати coltrane`); both lists show 10 at a time, and a longer one gets « Назад / Ще » buttons that page through it in place, for whoever asked (others' presses do nothing) (`що переслухати` pages through one shuffle, without repeats); `@<bot> пропусти` (or `пропускаю`, `скіпаю`, `скіп`, `пропуск`, `skip`) in reply to a release drops it from that list and the reminders, 5 times a calendar month (unused skips don't carry over). `@<bot> вгадай реліз` (or `вгадай`) is a game: the bot shows another member's review of a song or an album from the chat, picked at random from the chat and its hidden archive of imported reviews, which only this game reads (one you haven't had yet, 2+ words, about the music or anything else about the release, such as its cover; the artist, song, album, tracks and band members hidden by the AI, Cyrillic spellings too) and six songs (for a song) or six albums (for an album) as buttons; only the player's press counts, the answer edits the message with ✅/❌ (and the wrong pick), who wrote the review and their score, and the player's tally in the chat, and the release buttons give way to 🎯 Ще раз, which starts the next round. A release only in a ratings import has no message to reply to: re-share it, then skip that share (the re-share also puts it in everyone else's list). Release metadata comes from YouTube oEmbed, the iTunes Lookup API, the public Spotify page (no API, best-effort) and Discogs; the year of a release Discogs doesn't have (new or little-known music) comes from its public YouTube or Spotify page; the same release shared from different platforms is one release. Once a release is resolved, the bot looks for it on the other platforms (Apple Music via iTunes Search; Spotify and YouTube Music only for albums, via MusicBrainz) and keeps the links it finds, so sharing one of them later lands on the same release. The bot's reply to a share names the release at once, with a second line linking it on YouTube Music · Apple Music · Spotify (whichever are known); links found after the reply are added to it by an edit |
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

**From January 1, 2027 (Kyiv)** the rules change by themselves
([`Zhmykhcoins::Bank`](app/services/zhmykhcoins/bank.rb) and
[`Transfer`](app/services/zhmykhcoins/transfer.rb)):

- The 2026 гатильня recap announces all this just before its last message, if
  it's posted before January 1.
- Everyone starts over with 1000, Гатун року with 2000. Older points stay in the
  database for the stats but no longer count.
- The chats in `ZHMYKHCOINS_BANK_CHAT_IDS` share one bank: one balance per
  member, one daily allowance, and one Monday summary, in the first chat listed.
  Set it before January 1: chats that open apart each hand out their own 1000.
- The first 100 given a day are free; the rest come out of the giver's balance,
  with no daily limit. Taking costs the taker half of what they take, and what's
  paid is gone.
- No balance goes below zero: a take, a gift or a 4th coffee is cut down to
  what's there, and rock-paper-scissors and anecdotes are refused without enough.

- Duels ([`Duels`](app/services/duels.rb)), which start earlier, as soon as the
  recap has posted that announcement: `дуель 300` in reply to someone, or
  `@<bot> дуель @нік 300`, offers rock-paper-scissors for 300 each. The opponent
  presses Прийняти or Злякатись, both stakes are held, and each picks in secret
  with buttons; a draw means another round. The winner takes both stakes.
  After an hour without an answer they go back.
- Where Camerton is on too ([`MusicRewards`](app/services/zhmykhcoins/music_rewards.rb),
  [`Achievements::Payout`](app/services/achievements/payout.rb)): sharing a track
  new to the chat pays 10, an album 20 (3 a day); scoring someone else's song 20,
  album 50 (5 a day). Achievements pay 10–150 once per period, Серія at each
  milestone, and Найзневаженіший камертон costs 25; the announcement says how
  much. A removed review or lost achievement takes its жмихкоїни back, but never
  below zero.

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

`/menu` or a bare `@<bot>` ([`BotMenu`](app/services/bot_menu.rb)) opens one
menu that fits the chat: the гатильня buttons in default mode (rock-paper-scissors,
мій баланс, мій ліміт, stats, removing your last coffee or gato, the free
commands, and образь когось and анекдот for жмихкоїни), Camerton's where it's on, a choice of the two when both apply, and
Camerton's with a 💰 Жмихкоїни button in accountant mode. The menu is deleted
once a command is picked, except rock-paper-scissors, which stays for another go
(Telegram won't let a bot delete a message older than 48 hours, unless it's an
admin who may; such a menu stays). A removal asks first,
names the record's time, and only its owner can confirm; the paid ones ask
"Точно?" and charge once, only who pressed. In a default-mode chat
without Camerton, a bare `@<bot>` in reply to a message still asks the AI about it.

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
| `YEAR_RECAP_OWNER_ID` | no | Telegram user id of the one member who can post a year recap (`@<bot> підсумки року камертон\|гатильня [year]`) |
| `YEAR_RECAP_POINTS_CHAT_ID` | no | Telegram id of another chat whose жмихкоїни and laughs (the five funniest messages, [`Gatylnia::Laughter`](app/services/gatylnia/laughter.rb)) also count in the гатильня recap |
| `IGNORED_USER_IDS` | no | Telegram user ids, separated by commas, left out of balances, the 2027 starting жмихкоїни, `гатуни за …`, random picks and achievement percentages; the year recap still counts them |
| `ZHMYKHCOINS_BANK_CHAT_IDS` | no | Telegram ids, separated by commas, of the chats that share one жмихкоїни bank from January 1, 2027; the first one gets the weekly summary |
| `YEAR_RECAP_TEST_CHAT_ID`, `YEAR_RECAP_SOURCE_CHAT_ID` | no | Rehearsal of the Камертон recap: in the test chat it's built from the source chat |
| `DATABASE_URL` | production | Postgres connection |
| `RAILS_MAX_THREADS` | no | Puma threads (default 3) |

### Preparing the Камертон recap

The recap opens with who called whom підор, the five funniest messages (text and video messages), the
five funniest Instagram Reels and YouTube Shorts and the year's biggest
discussions, then goes on to the music. The laughs are counted when it's posted
([`Camerton::YearRecapLaughs`](app/services/camerton/year_recap_laughs.rb)).
Three things are saved in the chat's `YearRecap` ahead of time, and every run
keeps them; without them their part is simply left out:

- `discussions`: the AI's summaries, too expensive to write on every run
- `earlier`: laughs from a chat export, for the part of the year the bot has no
  messages of
- `name_calling`: who called whom підор (the opening section), counted by hand
  up to its `until`; every run adds the messages since
  ([`YearRecapWord`](app/services/year_recap_word.rb))

The гатильня recap opens the same way, with who called whom мразь, тварь,
гнида or скотина (`insults`) and who mentions маткор (`mathcore`). Without a
saved part the bot counts all the messages it has of the year.

### Registering the webhook

The bot must be an admin in the chat to receive reaction updates.

```bash
bin/rails telegram:configure_webhook   # set the webhook with the secret and allowed update types (re-run when ALLOWED_UPDATES changes)
bin/rails telegram:configure_commands  # list /menu in the groups' Menu button (re-run when TelegramBotCommands changes)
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
| `camerton:import_guess_archive` | Import releases and reviews from another chat (as JSON) for `вгадай реліз` only, hidden from everything else |
| `camerton:mark_guessable` | Ask the AI which old replies without a score or summary still suit `вгадай реліз` |
| `camerton:discogs_backfill` | Look up Discogs genres, styles and years for releases never checked (imported ones); `RECHECK_UNMATCHED=1` also asks again about those checked with no match |
| `camerton:fill_missing_years` | Give releases Discogs has no year for the one their YouTube or Spotify page shows |
| `camerton:merge_duplicate_releases` | Merge releases that are the same song or album |
| `camerton:strip_edition_notes` | Drop edition notes such as "(2022 Remaster)" or "(Single Version)" from release titles |
| `gato:import_history` | Rebuild a chat's gato entries for a time range from an HTML export |
| `chats:negate_pre_supergroup_ids` | Fix message numbers from before a group became a supergroup |
