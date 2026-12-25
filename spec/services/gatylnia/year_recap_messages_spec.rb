require "rails_helper"

RSpec.describe Gatylnia::YearRecapMessages do
  subject(:texts) { parts.filter_map { |part| part["text"] } }

  let(:parts) { described_class.new(chat: chat, data: data).parts }
  let(:chat) { create(:chat) }
  let(:band) { create(:chat, title: "Гурт & Ко", telegram_id: "-1009999999999") }
  let(:olya) { create(:user, first_name: "Оля", last_name: nil, username: "olya") }
  let(:petro) { create(:user, first_name: "Петро", last_name: nil, username: nil, telegram_id: "555") }
  let(:ivan) { create(:user, first_name: "Іван", last_name: nil, username: "ivan") }

  # The жмихкоїни news has a spec of its own below, whatever today's date.
  before { allow(Zhmykhcoins::Announcement).to receive(:due?).and_return(false) }

  let(:empty) { JSON.parse(Gatylnia::YearRecapBuilder.new(chat: chat, year: 2026, now: Time.zone.local(2026, 12, 31, 11)).call.to_json) }
  let(:data) { empty }

  def row(user, total) = { "user_id" => user.id, "total" => total }

  def section(ranking, since:, record:)
    {
      "since" => since, "total" => ranking.sum { |member| member["total"] }, "ranking" => ranking,
      "top_days" => [ { "date" => "2026-06-14", "total" => 10, "people" => 3 }, { "date" => "2026-03-02", "total" => 8, "people" => 2 } ],
      "busiest_month" => { "month" => 6, "total" => 1104 }, "busiest_weekday" => { "weekday" => 5, "total" => 190 },
      "busiest_hour" => { "hour" => 23, "total" => 90 }, "record_day" => { "user_id" => record.id, "date" => "2026-06-14", "total" => 5 }
    }
  end

  def message(user, total, givers:, id:, text: "жарт")
    { "chat_id" => band.id, "telegram_message_id" => id, "user_id" => user.id, "total" => total, "givers" => givers, "text" => text }
  end

  def member(user, gatos: 300, coffee: 98, push_ups: 2, points: 24_100, **jokes)
    { **jokes.stringify_keys, "user_id" => user.id, "gatos" => gatos, "gato_months" => [ 25 ] * 12, "gato_record" => { "date" => "2026-03-02", "total" => 4 }, "gato_streak" => 16,
      "coffee" => coffee, "push_ups" => push_ups, "points" => points }
  end

  let(:full) do
    empty.merge(
      "gatos" => section([ row(petro, 730), row(olya, 250), row(ivan, 115) ], since: "2026-01-01", record: olya),
      "gato_words" => {
        "different" => 14,
        "top" => [ { "word" => "покакав", "total" => 1343 }, { "word" => "гатю", "total" => 181 } ],
        "members" => [
          { "user_id" => olya.id, "favourite" => "покакав", "share" => 55, "different" => 11 },
          { "user_id" => petro.id, "favourite" => "гатю", "share" => 25, "different" => 12 }
        ]
      },
      "coffee" => section([ row(ivan, 21), row(olya, 2) ], since: "2026-10-12", record: ivan),
      "push_ups" => section([ row(olya, 11) ], since: "2026-10-25", record: olya),
      "points" => {
        "chat_ids" => [ chat.id, band.id ],
        "given" => section([ row(petro, 26_300) ], since: "2026-05-05", record: petro),
        "changes" => [ row(olya, 28_400), row(petro, -50) ],
        "spent" => [ row(ivan, 1200) ],
        "rps" => [ { "user_id" => ivan.id, "wins" => 6, "losses" => 1 } ],
        "top_messages" => [ message(petro, 1400, givers: 3, id: 11), message(olya, 900, givers: 1, id: 12, text: nil) ],
        "bottom_messages" => [ message(ivan, -250, givers: 2, id: 13) ]
      },
      "messages_since" => "2026-05-20",
      "titles" => [
        { "code" => "gato_streak", "user_ids" => [ petro.id ], "value" => 16 },
        { "code" => "gato_break", "user_ids" => [ ivan.id ], "value" => 9, "periods" => [ %w[2026-06-28 2026-07-07] ] },
        { "code" => "talker", "user_ids" => [ olya.id, ivan.id ], "value" => 1250 }
      ],
      "winner_ids" => [ petro.id ],
      "members" => [
        member(petro, gatos: 730, title: "Барон", roast: "Ти <живеш> там.", horoscope: "Сиди."),
        member(olya, gatos: 250, title: "Графиня", roast: "Слабко.", horoscope: "Бігом."),
        member(ivan, gatos: 115)
      ]
    )
  end

  it "only opens and closes the year when nothing happened" do
    expect(texts).to eq([ "🚽 Гатильня-2026: підсумки року. Сідайте зручніше, ви це вмієте.", "🎆 З Новим 2027-м! Гатіть далі, гатуни." ])
  end

  context "with a full year" do
    let(:data) { full }

    it "keeps the order, Гатун року last before the outro" do
      expect(texts.map { |text| text.lines.first.chomp }).to match([
        start_with("🚽 Гатильня-2026"), start_with("💪"), start_with("☕"), start_with("💰"),
        start_with("📈"), start_with("🥇"), start_with("📉"), start_with("🎭"), start_with("💩"), start_with("📖"),
        start_with("🚽 <b>Іван (@ivan)"), start_with("🚽 <b>Оля (@olya)"), start_with("🥁"), start_with("🏆💩"), start_with("🎆")
      ])
    end

    it "opens with who called whom what" do
      full["insults"] = {
        "days" => { "2026-06-04" => 4 }, "stems" => { "гнид" => 1, "мраз" => 1, "твар" => 3 },
        "pairs" => [ { "from" => olya.id, "to" => petro.id, "total" => 2 }, { "from" => olya.id, "to" => ivan.id, "total" => 1 } ]
      }

      expect(texts[1]).to eq(<<~TEXT.chomp)
        🐗 <b>Колгосп тварин</b>

        👑 <b>Мразь і тварь року</b>: Петро, 2 рази
        🗣 <b>Найчастіше обзивався</b>: Оля, 3 рази

        <b>Кого скільки разів обізвали</b>
        1. Петро — 2
        2. Іван — 1

        <b>Хто кого</b>
        Оля → Петро: 2
        Оля → Іван: 1

        💬 Повідомлень із цими словами за рік: 4
        🐷 «тварь» — 3, «гнида» — 1, «мразь» — 1
        😇 Петро не обізвав нікого
        😇 Іван не обізвав нікого
      TEXT
      expect(texts[2]).to start_with("💪")
    end

    it "then has who mentions маткор, closing with the saved message" do
      other = create(:chat)
      full["mathcore"] = {
        "days" => { "2026-01-01" => 1, "2026-05-06" => 2, "2026-05-10" => 1 }, "since" => "2026-05-01", "bot" => 2, "authors" => [ row(olya, 4) ],
        "prayer" => { "chat_id" => other.id, "telegram_message_id" => 9, "user_id" => petro.id, "date" => "2026-09-28", "text" => "Маткоре наш" }
      }

      expect(texts[1]).to eq(<<~TEXT.chomp)
        🎸 <b>Теорія маткору</b>

        Слово «маткор» прозвучало в 4 повідомленнях. Гатильня згадала його ще 2 рази.

        <b>Легенди маткору</b>
        1. Оля — 4

        📈 Найматкорніший місяць: травень (3 повідомлення)
        🔥 Рекорд за день: 6 травня (2 повідомлення)
        🕳 Найдовше без маткору: 3 дні (7 травня – 9 травня)

        🙏 А тепер помолимось. Петро, 28 вересня:
      TEXT
      expect(parts[2]["forward"]).to include("chat_id" => other.telegram_id, "message_id" => 9, "text" => "Маткоре наш")
    end

    it "writes push-ups and coffee, saying since when" do
      expect(texts[1]).to eq(<<~TEXT.chomp)
        💪 <b>Віджимання</b> (з 25 жовтня)
        Разом: 11 підходів

        1. Оля: 11

        Найкачковіший день: 14 червня, 10 підходів
      TEXT
      expect(texts[2]).to eq(<<~TEXT.chomp)
        ☕ <b>Кава</b> (з 12 жовтня)
        Разом: 23 кави

        1. Іван: 21
        2. Оля: 2

        Найкавовіші дні:
        1. 14 червня: 10
        2. 2 березня: 8

        Місяць: червень (1 104)
        Улюблена година: 23:00–00:00
        Рекорд за день: Іван, 5 кав (14 червня)
      TEXT
    end

    it "writes the жмихкоїни of both chats" do
      expect(texts[3]).to eq(<<~TEXT.chomp)
        💰 <b>Жмихкоїни</b> (з 5 травня, разом із чатом «Гурт &amp; Ко»)
        Подаровано: 26 300

        Хто скільки заробив:
        1. Оля: +28 400
        2. Петро: -50

        🎁 Найщедріше серце: Петро, 26 300 роздано
        💸 Найбільше витрачено: Іван, 1 200
        ✂️ Камінь-ножиці-папір: Іван, 6 перемог і 1 поразка

        Найщедріші дні:
        1. 14 червня: 10
        2. 2 березня: 8

        Місяць: червень (1 104)
      TEXT
    end

    it "forwards the pointed messages after their captions, the strongest last" do
      from = parts.index { |part| part["text"]&.start_with?("📈") }

      expect(parts[from, 6]).to eq([
        { "text" => "📈 <b>Топ-2 повідомлення року</b>\n\n🥈 Оля, +900 від 1 людини" },
        { "forward" => { "chat_id" => band.telegram_id, "message_id" => 12, "text" => nil, "gone" => described_class::POINTS_LEFT } },
        { "text" => "🥇 Петро, +1 400 від 3 людей" },
        { "forward" => { "chat_id" => band.telegram_id, "message_id" => 11, "text" => "жарт", "gone" => described_class::POINTS_LEFT } },
        { "text" => "📉 <b>Антитоп-1</b>\n\n1. Іван, -250 від 2 людей" },
        { "forward" => { "chat_id" => band.telegram_id, "message_id" => 13, "text" => "жарт", "gone" => described_class::POINTS_LEFT } }
      ])
    end

    it "forwards the funniest messages, the best last" do
      full["funniest_since"] = "2026-05-17"
      full["funniest"] = [
        { "chat_id" => band.id, "messages" => [ { "telegram_message_id" => 20, "text" => "я лох" }, { "telegram_message_id" => 21, "text" => "жарт" } ], "user_id" => petro.id, "author_name" => nil,
          "laughs" => [ { "user_id" => olya.id, "text" => "ахахахах" }, { "user_id" => ivan.id, "text" => "хаха" } ] },
        { "chat_id" => band.id, "messages" => [ { "telegram_message_id" => 22, "text" => nil } ], "user_id" => nil, "author_name" => "Гість <3",
          "laughs" => [ { "user_id" => ivan.id, "text" => "ах" * 80 } ] }
      ]
      at = parts.index { |part| part["text"].to_s.start_with?("😂") }

      expect(parts[at, 5]).to eq([
        { "text" => "😂 <b>Топ-2 найсмішніших повідомлень року</b> (з 17 травня)\n\n2. Гість &lt;3" },
        { "forward" => { "chat_id" => band.telegram_id, "message_id" => 22, "text" => nil, "gone" => described_class::LAUGHS_LEFT } },
        { "text" => "1. Петро", "quick" => true },
        { "forward" => { "chat_id" => band.telegram_id, "message_id" => 20, "text" => "я лох", "gone" => described_class::LAUGHS_LEFT } },
        { "forward" => { "chat_id" => band.telegram_id, "message_id" => 21, "text" => "жарт", "gone" => described_class::LAUGHS_LEFT } }
      ])
      expect(parts[at - 1]["text"]).to start_with("🎭")
    end

    it "writes the titles, a tie shared" do
      expect(texts[7]).to eq(<<~TEXT.chomp)
        🎭 <b>Окремі відзнаки</b>

        🗣 Балакун року: Оля, Іван, 1 250 повідомлень (з 20 травня)
        🔥 Найдовша серія гатінь: Петро, 16 днів поспіль
        🌵 Найдовша перерва між гатіннями: Іван, 9 днів (28 червня – 7 липня)
      TEXT
    end

    it "writes the gatos without saying who leads" do
      expect(texts[8]).to eq(<<~TEXT.chomp)
        💩 <b>Гатіння</b>
        Разом: 1 095, це 3,0 на день

        Найгатючіші дні:
        1. 14 червня: 10
        2. 2 березня: 8

        Місяць: червень (1 104)
        День тижня: пʼятниця (190)
        Година пік: 23:00–00:00
        Рекорд за день: Оля, 5 (14 червня)
      TEXT
    end

    it "writes the words gatos were logged with, favourites without counts" do
      expect(texts[9]).to eq(<<~TEXT.chomp)
        📖 <b>Словник гатуна</b>
        Різних слів за рік: 14

        Найпопулярніші:
        1. покакав: 1 343
        2. гатю: 181

        Улюблене слово:
        Оля: «покакав», 55% гатінь
        Петро: «гатю», 25% гатінь

        🎓 Найбагатший словник: Петро, 12 різних слів
      TEXT
    end

    it "shares the richest vocabulary on a tie, and has only the top without favourites" do
      full["gato_words"]["members"].each { |member| member["different"] = 3 }
      expect(texts[9]).to end_with("🎓 Найбагатший словник: Оля, Петро, 3 різні слова")

      full["gato_words"]["members"] = []
      again = described_class.new(chat: chat, data: full).parts.filter_map { |part| part["text"] }
      expect(again[9]).to end_with("2. гатю: 181")
    end

    it "has a text card with the jokes per member, the fewest gatos first" do
      expect(texts[10]).to start_with("🚽 <b>Іван (@ivan), твій 2026</b>\nГатінь: 115").and(end_with("Жмихкоїни: +24 100"))
      expect(texts[11]).to eq(<<~TEXT.chomp)
        🚽 <b>Оля (@olya), твій 2026</b>
        Гатінь: 250, рекорд 4 за день (2 березня)
        Найдовша серія гатінь: 16 днів
        Кав: 98
        Підходів: 2
        Жмихкоїни: +24 100
        🔥 Слабко.
        🔮 Гороскоп на 2027: Бігом.
      TEXT
    end

    it "sends each image card before its text card, the winner's last of all" do
      cards = parts.filter_map { |part| part["card"] }

      expect(cards.map { |card| card.values_at("name", "winner") })
        .to eq([ [ "Іван · @ivan", false ], [ "Оля · @olya", false ], [ "Петро", true ] ])
      expect(parts[-2]).to eq("card" => cards.last)
      expect(parts[parts.index("card" => cards.first) + 1]["text"]).to start_with("🚽 <b>Іван")
      expect(cards.last).to include(
        "recap" => "gatylnia", "telegram_id" => "555", "year" => 2026, "title" => "Барон", "gatos" => 730,
        "gato_months" => [ 25 ] * 12, "gato_record" => 4, "gato_streak" => 16, "coffee" => 98, "push_ups" => 2, "points" => 24_100
      )
    end

    it "announces Гатун року after a drum roll, without a ranking" do
      expect(texts[-3, 2]).to eq([
        "🥁 А тепер головне…",
        %(🏆💩 <b>ГАТУН РОКУ 2026: <a href="tg://user?id=555">Петро</a></b>\n\n730 гатінь. Унітаз пишається тобою.\n\n) +
          "🔥 Ти &lt;живеш&gt; там.\n🔮 Гороскоп на 2027: Сиди."
      ])
    end

    it "shares Гатун року on a tie, a card each" do
      full.merge!("winner_ids" => [ petro.id, olya.id ])

      expect(texts[-2]).to include("Петро</a>, Оля (@olya)</b>", "Унітаз пишається вами.")
      expect(parts[-3, 2].map { |part| part.dig("card", "winner") }).to eq([ true, true ])
    end

    it "has the жмихкоїни news while it's due, between the winner's card and the outro" do
      allow(Zhmykhcoins::Announcement).to receive(:due?).with(2026).and_return(true)

      expect(parts[-3]).to include("card" => include("winner" => true))
      expect(parts[-2]["text"]).to start_with("💰 <b>І ще одне").and include("а Гатун року, Петро, з <b>2000</b>")
    end

    it "calls members by their pseudonyms, escaped" do
      create(:chat_user, chat: chat, user: olya, pseudonym: "<Оля>", pseudonym_key: "<оля>")

      expect(texts[1]).to include("1. &lt;Оля&gt;: 11")
    end

    it "runs four queries" do
      data
      count = 0
      counter = ->(*, payload) { count += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { parts }

      expect(count).to eq(4)
    end
  end
end
