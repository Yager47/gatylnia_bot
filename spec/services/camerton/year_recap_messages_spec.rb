require "rails_helper"

RSpec.describe Camerton::YearRecapMessages do
  subject(:texts) { parts.filter_map { |part| part["text"] } }

  let(:parts) { described_class.new(chat: chat, data: data).parts }

  let(:chat) { create(:chat, telegram_id: "-1001234567890", camerton_enabled: true) }
  let(:olya) { create(:user, username: "olya", chats: [ chat ]) }
  let(:petro) { create(:user, username: "petro", chats: [ chat ]) }
  let(:song) { create(:release, :resolved, artist: "Queen", title: "Bohemian Rhapsody") }
  let(:album) { create(:release, :resolved, :album, artist: "Burial", title: "Untrue") }
  let(:imported) { create(:release, :resolved, artist: "Low", title: "Words") }

  let(:empty) do
    {
      "year" => 2026,
      "totals" => { "shares" => 0, "releases" => 0, "albums" => 0, "songs" => 0, "scores" => 0, "people" => 0, "average" => nil, "busiest_month" => nil },
      "top_songs" => [], "bottom_songs" => [], "top_albums" => [], "bottom_albums" => [],
      "awards" => [], "members" => [], "hours" => [], "years" => [], "top_new" => [], "bottom_new" => [], "trivia" => {}
    }
  end
  let(:data) { empty }

  before do
    create(:release_share, chat: chat, release: song, user: olya, telegram_message_id: 41, shared_at: 2.days.ago)
    create(:release_share, chat: chat, release: song, user: petro, telegram_message_id: 77, shared_at: 1.day.ago)
    create(:release_share, chat: chat, release: album, user: petro, telegram_message_id: 42)
  end

  def count_queries(&block)
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
    count
  end

  def song_link = %(<a href="https://t.me/c/1234567890/77">🎵 Queen — Bohemian Rhapsody</a>)
  def album_link = %(<a href="https://t.me/c/1234567890/42">💿 Burial — Untrue</a>)

  it "opens and closes the year, with the numbers between, even when nothing happened" do
    expect(texts).to eq([
      "🎧 Камертон-2026: підсумки року. Сідайте зручніше — роздаємо «Греммі».",
      "📊 2026 у цифрах\n\nСкинули: 0 посилань — 0 релізів (0 альбомів, 0 пісень)\nОцінок цього року не було.",
      "🎆 З Новим 2027-м! Слухаємо далі, камертони."
    ])
  end

  context "with laughs and discussions" do
    def laughed(user, messages, at:, name: nil)
      { "chat_id" => chat.id, "at" => at, "user_id" => user&.id, "author_name" => name, "messages" => messages, "letters" => 6, "laughs" => [] }
    end

    let(:data) do
      empty.merge(
        "funniest" => [
          laughed(olya, [ { "telegram_message_id" => 5, "text" => "жарт" } ], at: "2026-11-07T00:30:00+02:00"),
          laughed(nil, [ { "text" => "старий <жарт>" } ], at: "2026-03-08T12:00:00+02:00", name: "Гість <3")
        ],
        "clips" => [ laughed(petro, [ { "telegram_message_id" => 9, "text" => nil, "telegram_chat_id" => "-100555" } ], at: "2026-08-01T12:00:00+03:00") ],
        "discussions" => [
          { "place" => 1, "topic" => "Хто <кращий>", "started_at" => "2026-01-12T19:05", "messages" => 353, "agreement" => 40, "summary" => "Довго & емоційно." },
          { "place" => 2, "topic" => "Матриця", "started_at" => "2026-03-03T10:00", "messages" => 54, "agreement" => 10, "summary" => "Коротко." }
        ]
      )
    end

    it "opens with them, the best last, each discussion on its own, and then turns to music" do
      olya_name, petro_name = [ olya, petro ].map { |user| ERB::Util.html_escape(chat.member_names.name(user)) }

      expect(parts.first(9)).to eq([
        { "text" => "🎧 Камертон-2026: підсумки року. Сідайте зручніше — роздаємо «Греммі». Але перед цим..." },
        { "text" => "😂 <b>Топ-2 найсмішніших повідомлень року</b>\n\n2. Гість &lt;3 (8 березня)\n«старий &lt;жарт&gt;»" },
        { "text" => "1. #{olya_name} (7 листопада)", "quick" => true },
        { "forward" => { "chat_id" => chat.telegram_id, "message_id" => 5, "text" => "жарт", "gone" => described_class::MESSAGE_LEFT } },
        { "text" => "📱 <b>Топ-1 найсмішніших відео року</b>\n\n1. #{petro_name} (1 серпня)" },
        { "forward" => { "chat_id" => "-100555", "message_id" => 9, "text" => nil, "gone" => described_class::CLIP_LEFT } },
        { "text" => "🥊 <b>Найемоційніші дискусії року</b>" },
        { "text" => "<b>2. Матриця</b>\n3 березня · 54 повідомлення · згода 10%\n\nКоротко." },
        { "text" => "<b>1. Хто &lt;кращий&gt;</b>\n12 січня · 353 повідомлення · згода 40%\n\nДовго &amp; емоційно." }
      ])
      expect(texts[-3]).to eq("🎶 Посміялись, посперечались — тепер до музики.")
    end
  end

  context "with who called whom підор" do
    let(:data) do
      empty.merge("name_calling" => {
        "pairs" => [ { "from" => petro.id, "to" => olya.id, "count" => 2 }, { "from" => olya.id, "to" => petro.id, "count" => 21 } ],
        "everyone" => 5, "messages" => 40, "month" => { "month" => 5, "messages" => 12 }, "day" => { "date" => "2026-05-26", "messages" => 3 }
      })
    end

    it "opens with it" do
      olya_name, petro_name = [ olya, petro ].map { |user| ERB::Util.html_escape(chat.member_names.name(user)) }

      expect(texts.first).to end_with("Але перед цим...")
      expect(texts.second).to eq(<<~HTML.strip)
        📖 <b>Критика чистого підара</b>

        🏳️‍🌈 <b>Підор року:</b> #{petro_name}, 21 раз
        🗣 <b>Найчастіше обзивався:</b> #{olya_name}, 21 раз

        <b>Кого скільки разів обізвали</b>
        1. #{petro_name} — 21
        2. #{olya_name} — 2

        <b>Хто кого</b>
        #{olya_name} → #{petro_name}: 21
        #{petro_name} → #{olya_name}: 2

        📢 Усіх одразу («ви підари»): 5 разів
        💬 Повідомлень із цим словом за рік: 40
        📈 Найпідорніший місяць: травень (12 повідомлень)
        🔥 Рекорд за день: 26 травня (3 повідомлення)
      HTML
      expect(texts.third).to start_with("🎶 Посміялись")
    end
  end

  context "with a full year" do
    let(:data) do
      empty.merge(
        "totals" => { "shares" => 21, "releases" => 2, "albums" => 1, "songs" => 1, "scores" => 3, "people" => 2, "average" => 7.33,
                      "busiest_month" => { "month" => 10, "shares" => 1 } },
        "top_songs" => [ { "release_id" => song.id, "average" => 9.5, "scores" => 2 } ],
        "bottom_songs" => [ { "release_id" => song.id, "average" => 2.0, "scores" => 2 } ],
        "top_albums" => [ { "release_id" => album.id, "average" => 8.0, "scores" => 2 } ],
        "bottom_albums" => [ { "release_id" => album.id, "average" => 3.0, "scores" => 2 } ],
        "bottom_new" => [ { "release_id" => album.id, "average" => 3.0, "scores" => 2 } ],
        "top_new" => [ { "release_id" => song.id, "average" => 9.5, "scores" => 2 } ],
        "hours" => [
          { "user_id" => petro.id, "hour" => 23, "shares" => 9, "total" => 21 }, { "user_id" => olya.id, "hour" => 9, "shares" => 2, "total" => 3 }
        ],
        "years" => [
          { "user_id" => petro.id, "year" => 1997, "releases" => 2 }
        ],
        "trivia" => {
          "decade" => { "decade" => 1990, "releases" => 2 },
          "artist_of_the_chat" => { "name" => "AC/DC & Co", "releases" => 5 }, "style" => { "name" => "Shoegaze", "releases" => 21 },
          "weekday" => { "weekday" => 5, "shares" => 4 }, "record_day" => { "user_id" => petro.id, "date" => "2026-03-12", "shares" => 11 },
          "divisive" => { "release_id" => album.id, "low" => 2, "high" => 10 }
        },
        "awards" => [
          { "code" => "sharer", "user_ids" => [ petro.id ], "value" => 7.41 },
          { "code" => "critic", "user_ids" => [ olya.id, petro.id ], "value" => 22 },
          { "code" => "grumbler", "user_ids" => [ olya.id ], "value" => 1 },
          { "code" => "turncoat", "user_ids" => [ olya.id ], "value" => 3 },
          { "code" => "archaeologist", "user_ids" => [ olya.id ], "value" => 5 }
        ],
        "members" => [
          {
            "user_id" => olya.id, "scores" => 22, "average" => 7.42, "score_counts" => [ 2, 0, 0, 0, 0, 0, 5, 9, 4, 2 ],
            "favourite" => { "release_id" => song.id, "score" => 10, "summary" => "каже, що <шедевр>" },
            "hated" => { "release_id" => imported.id, "score" => 1, "summary" => nil },
            "top_artist" => { "name" => "AC/DC & Co", "scores" => 2, "average" => 8.0 },
            "top_styles" => [ { "name" => "Rock", "scores" => 3 }, { "name" => "Jazz", "scores" => 2 } ],
            "longest_streak" => { "days" => 12, "from" => "2026-10-26", "to" => "2026-11-06" },
            "achievements" => { "count" => 92, "rarest_code" => "song_eater" },
            "change_of_mind" => { "release_id" => album.id, "from" => 5, "to" => 1 },
            "best_share" => { "release_id" => song.id, "average" => 10.0, "scores" => 2 },
            "title" => "Рок-відлюдниця", "roast" => "Ти слухаєш <попсу>.", "horoscope" => "Зірки радять Burial."
          },
          {
            "user_id" => petro.id, "scores" => 1, "average" => 6.0, "score_counts" => [ 0, 0, 0, 0, 0, 1, 0, 0, 0, 0 ],
            "favourite" => { "release_id" => album.id, "score" => 6, "summary" => "" }, "hated" => nil,
            "top_artist" => nil, "top_styles" => [], "longest_streak" => nil, "achievements" => nil,
            "change_of_mind" => nil, "best_share" => nil
          }
        ]
      )
    end

    it "goes from the bottom to the top, then to the awards and cards" do
      expect(texts.map(&:lines).map(&:first).map(&:chomp)).to eq([
        "🎧 Камертон-2026: підсумки року. Сідайте зручніше — роздаємо «Греммі».",
        "📊 2026 у цифрах",
        "🕰 <b>Коли ми скидаємо музику найчастіше</b>",
        "📆 <b>Музику якого року ми скидаємо найчастіше</b>",
        "🎲 <b>Цікаві дрібниці</b>",
        "🗑 Дно пісень року:",
        "🗑 Дно альбомів року:",
        "🥀 Найгірше з музики 2026 року:",
        "🆕 Найкраще з музики 2026 року:",
        "🏆 Топ пісень року:",
        "🏆 Топ альбомів року:",
        "🎛 <b>Камертон року</b>: @petro — скинуті релізи отримали в середньому 7.4",
        "🧐 <b>Критик року</b>: @olya, @petro — 22 оцінки",
        "😤 <b>Буркотун року</b>: @olya — 1 оцінка 1–3",
        "🔄 <b>Перевзувач року</b>: @olya — 3 зміни оцінки",
        "🏺 <b>Археолог року</b>: @olya — 5 оцінок давніх релізів",
        "🎧 @olya — твій 2026",
        "🎧 @petro — твій 2026",
        "🎆 З Новим 2027-м! Слухаємо далі, камертони."
      ])
    end

    it "tells when each member shares music and the curiosities, notifying nobody" do
      olya_name, petro_name = [ olya, petro ].map { |user| ERB::Util.html_escape(chat.member_names.name(user)) }

      expect(texts[2]).to end_with("\n\n🦉 #{petro_name}: 23:00–00:00 (9 з 21 посилання)\n🌅 #{olya_name}: 09:00–10:00 (2 з 3 посилань)")
      expect(texts[3]).to end_with("\n\n👤 #{petro_name}: 1997 (2 релізи)")
      expect(texts[4]).to eq(<<~HTML.strip)
        🎲 <b>Цікаві дрібниці</b>

        📼 Улюблене десятиліття: 1990-ті (2 релізи)
        🎤 Артист чату: AC/DC &amp; Co (5 релізів)
        🎼 Стиль року: Shoegaze (21 реліз)
        📅 Наймузичніший день тижня: пʼятниця (4 посилання)
        🚛 Рекорд за день: #{petro_name}, 11 посилань (12 березня)
        ⚔️ Найсуперечливіший реліз: #{album_link}, оцінки від 2 до 10
      HTML
    end

    it "puts each member's image card just before their text card, names resolved" do
      expect(parts.map { |part| part.keys.sole }).to eq(%w[text] * 16 + %w[card text card text text])
      expect(parts[16]["card"]).to eq(
        "name" => "@olya", "telegram_id" => olya.telegram_id, "year" => 2026, "title" => "Рок-відлюдниця", "scores" => 22, "average" => 7.42,
        "streak_days" => 12, "achievements" => 92, "score_counts" => [ 2, 0, 0, 0, 0, 0, 5, 9, 4, 2 ],
        "artist" => "AC/DC & Co", "styles" => %w[Rock Jazz]
      )
      expect(parts[18]["card"]).to include("name" => "@petro", "title" => nil, "streak_days" => nil, "achievements" => nil, "artist" => nil, "styles" => [])
    end

    it "names a member without a username on the image card by pseudonym" do
      olya.update!(username: nil)
      ChatUser.find_by!(chat: chat, user: olya).update!(pseudonym: "Королева", pseudonym_key: "королева")

      expect(parts[16]["card"]["name"]).to eq("Королева")
    end

    it "gives the year in numbers" do
      expect(texts[1]).to eq(<<~TEXT.strip)
        📊 2026 у цифрах

        Скинули: 21 посилання — 2 релізи (1 альбом, 1 пісня)
        Оцінок: 3 від 2 людей, середня 7.3
        Найактивніший місяць: жовтень (1 посилання)
      TEXT
    end

    it "lists releases linked to their latest share, with average and count" do
      expect(texts[5]).to eq("🗑 Дно пісень року:\n\n1. #{song_link} · 2 (2 оцінки)")
      expect(texts[10]).to eq("🏆 Топ альбомів року:\n\n1. #{album_link} · 8 (2 оцінки)")
    end

    it "fills a member's card, escaping what members and Discogs wrote" do
      expect(texts[16]).to eq(<<~HTML.strip)
        🎧 @olya — твій 2026
        Оцінок: 22, середня 7.4

        💚 Найбільше зайшло: #{song_link} — 10
        <i>«каже, що &lt;шедевр&gt;»</i>
        💔 Найменше зайшло: <a href="#{imported.url}">🎵 Low — Words</a> — 1
        🎤 Артист року: AC/DC &amp; Co (2 оцінки, середня 8)
        🎼 Стилі: Rock, Jazz
        🔥 Найдовша серія: 12 днів (26.10–06.11)
        🏆 Ачівок: 92, найрідкісніша — «Пісенний Пожирач»
        🔄 Найбільше передумування: #{album_link} 5 → 1
        🎛 Найкращий твій реліз: #{song_link} — 10 від інших

        🔥 Ти слухаєш &lt;попсу&gt;.

        🔮 Гороскоп на 2027: Зірки радять Burial.
      HTML
    end

    it "leaves out the lines a member has nothing for" do
      expect(texts[17]).to eq("🎧 @petro — твій 2026\nОцінок: 1, середня 6\n\n💚 Найбільше зайшло: #{album_link} — 6")
    end

    it "mentions a member without a username by a link, by pseudonym if they have one" do
      olya.update!(username: nil)
      ChatUser.find_by!(chat: chat, user: olya).update!(pseudonym: "Королева", pseudonym_key: "королева")

      expect(texts[16].lines.first).to eq(%(🎧 <a href="tg://user?id=#{olya.telegram_id}">Королева</a> — твій 2026\n))
    end

    it "runs a fixed number of queries" do
      parts = described_class.new(chat: chat, data: data)

      expect(count_queries { parts.parts }).to eq(5)
    end
  end
end
