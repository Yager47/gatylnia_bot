require "erb"

module Gatylnia
  # The гатильня year recap's messages, in the order they go out, as Telegram
  # HTML: intro, who called whom what, маткор, push-ups, coffee, жмихкоїни with the messages that got and
  # lost the most (forwarded), titles, the funniest messages (forwarded),
  # gatos, the words they were logged with, an image and a text card per
  # member, Гатун року with their image card, in 2026 the news about жмихкоїни (Zhmykhcoins::Announcement),
  # outro. A section with nothing in it is left out. `data` is
  # YearRecapBuilder's with YearRecapAi's lines;
  # `chat` is the chat it was built from, whose members' names and
  # pseudonyms are used. A fixed number of queries however long the recap is.
  #
  # The gato sections don't say how many anyone has (favourite words are in
  # percent): the cards do, from the fewest up to the winner's.
  class YearRecapMessages
    MONTHS = Camerton::Stats::MONTHS
    # "14 червня", "з травня"
    MONTHS_OF = TelegramExport::HtmlParser::MONTHS
    WEEKDAYS = %w[понеділок вівторок середа четвер пʼятниця субота неділя].freeze
    MEDALS = %w[🥇 🥈 🥉].freeze
    # What's left of a forwarded message that was deleted and had no text.
    POINTS_LEFT = "🕳 Саме повідомлення вже зникло, а жмихкоїни лишились.".freeze
    LAUGHS_LEFT = "🕳 Саме повідомлення вже зникло, а сміх лишився.".freeze
    PRAYER_LEFT = "🕳 Сама молитва вже зникла, а маткор лишився.".freeze
    # YearRecapBuilder::INSULTS' stems => what they're called in the recap.
    INSULTS = { "твар" => "тварь", "мраз" => "мразь", "гнид" => "гнида", "скот" => "скотина" }.freeze
    # Of a deleted message quoted instead of forwarded.
    QUOTE_LIMIT = 1000

    # code => [icon, title, what the value means]
    TITLES = {
      "talker" => [ "🗣", "Балакун року", ->(value) { count(value, "повідомлення", "повідомлення", "повідомлень") } ],
      "most_reactions" => [ "❤️", "Улюбленець реакцій", ->(value) { count(value, "реакція", "реакції", "реакцій") } ],
      "night_gato" => [ "🌙", "Нічний гатун", ->(value) { count(value, "нічне гатіння", "нічні гатіння", "нічних гатінь") } ],
      "gato_streak" => [ "🔥", "Найдовша серія гатінь", ->(value) { "#{count(value, 'день', 'дні', 'днів')} поспіль" } ],
      "gato_break" => [ "🌵", "Найдовша перерва між гатіннями", ->(value) { count(value, "день", "дні", "днів") } ]
    }.freeze

    # "1 100 жмихкоїнів"
    def self.count(number, *forms)
      "#{number(number)} #{Plural.word(number, *forms)}"
    end

    def self.number(value)
      ActiveSupport::NumberHelper.number_to_delimited(value, delimiter: " ", separator: ",")
    end

    def initialize(chat:, data:)
      @chat = chat
      @data = data
      @year = data.fetch("year")
    end

    # [{ "text" => html } { "card" => YearRecapCard's hash } or
    # { "forward" => { chat_id, message_id, text, gone } }, ...], ready for YearRecapDelivery#parts.
    def parts
      [
        "🚽 Гатильня-#{@year}: підсумки року. Сідайте зручніше, ви це вмієте.",
        insults,
        *mathcore,
        push_ups,
        coffee,
        points,
        *pointed_messages("top_messages", "📈 <b>Топ-%d повідомлення року</b>") { |index| MEDALS.fetch(index) },
        *pointed_messages("bottom_messages", "📉 <b>Антитоп-%d</b>") { |index| "#{index + 1}." },
        titles,
        *funniest,
        gatos,
        gato_words,
        *cards,
        *gatun_of_the_year,
        announcement,
        "🎆 З Новим #{@year + 1}-м! Гатіть далі, гатуни."
      ].compact.map { |part| part.is_a?(Hash) ? part : { "text" => part } }
    end

    private

    def insults
      stats = YearRecapWordStats.new(@data["insults"])
      return if stats.pairs.empty?

      called, callers = stats.called, stats.callers
      stems = @data.dig("insults", "stems").sort_by { |stem, total| [ -total, stem ] }
      blocks(
        [ "🐗 <b>Колгосп тварин</b>" ],
        [
          leader("👑 <b>Мразь і тварь року</b>", called) { |total| times(total) },
          leader("🗣 <b>Найчастіше обзивався</b>", callers) { |total| times(total) }
        ],
        [ "<b>Кого скільки разів обізвали</b>", *places(called) ],
        [ "<b>Хто кого</b>", *stats.pairs.map { |pair| "#{name(pair['from'])} → #{name(pair['to'])}: #{number(pair['total'])}" } ],
        [
          "💬 Повідомлень із цими словами за рік: #{number(stats.messages)}",
          "🐷 #{stems.map { |stem, total| "«#{INSULTS.fetch(stem)}» — #{number(total)}" }.join(', ')}",
          *(called.pluck("user_id") - callers.pluck("user_id")).map { |user_id| "😇 #{name(user_id)} не обізвав нікого" }
        ]
      )
    end

    # "prayer" is a message saved ahead to close the section with, forwarded:
    # { "chat_id", "telegram_message_id", "user_id", "date", "text" }.
    def mathcore
      stats = YearRecapWordStats.new(@data["mathcore"])
      return [] if stats.authors.empty?

      prayer = @data.dig("mathcore", "prayer")
      [
        blocks(*mathcore_lines(stats), ([ "🙏 А тепер помолимось. #{name(prayer['user_id'])}, #{date(prayer['date'])}:" ] if prayer)),
        (forward(prayer, gone: PRAYER_LEFT) if prayer)
      ].compact
    end

    def mathcore_lines(stats)
      month, in_month = stats.busiest_month
      day, in_day = stats.record_day
      silence = stats.longest_break
      [
        [ "🎸 <b>Теорія маткору</b>" ],
        [ "Слово «маткор» прозвучало в #{count(stats.messages, 'повідомленні', 'повідомленнях', 'повідомленнях')}. " \
          "Гатильня згадала його ще #{count(@data.dig('mathcore', 'bot'), 'раз', 'рази', 'разів')}." ],
        [ "<b>Легенди маткору</b>", *places(stats.authors) ],
        [
          "📈 Найматкорніший місяць: #{MONTHS.fetch(month - 1)} (#{messages_count(in_month)})",
          "🔥 Рекорд за день: #{date(day.iso8601)} (#{messages_count(in_day)})",
          ("🕳 Найдовше без маткору: #{count(silence.count, 'день', 'дні', 'днів')} (#{date(silence.begin.iso8601)} – #{date(silence.end.iso8601)})" if silence)
        ]
      ]
    end

    def push_ups
      section = @data.fetch("push_ups")
      return if section["total"].zero?

      best = section["top_days"].first
      blocks(
        [ "💪 <b>Віджимання</b>#{since(section['since'])}", "Разом: #{sets(section['total'])}" ],
        ranking(section["ranking"]),
        [ "Найкачковіший день: #{date(best['date'])}, #{sets(best['total'])}" ]
      )
    end

    def coffee
      section = @data.fetch("coffee")
      return if section["total"].zero?

      record = section["record_day"]
      blocks(
        [ "☕ <b>Кава</b>#{since(section['since'])}", "Разом: #{cups(section['total'])}" ],
        ranking(section["ranking"]),
        top_days("Найкавовіші дні:", section),
        [
          month_line(section),
          "Улюблена година: #{hour(section)}",
          "Рекорд за день: #{name(record['user_id'])}, #{cups(record['total'])} (#{date(record['date'])})"
        ]
      )
    end

    def points
      section = @data.fetch("points")
      given = section.fetch("given")
      return if section["changes"].empty?

      blocks(
        [ "💰 <b>Жмихкоїни</b>#{points_scope(section, given)}", ("Подаровано: #{number(given['total'])}" if given["total"].positive?) ],
        [ "Хто скільки заробив:", *ranking(section["changes"]) { |total| signed(total) } ],
        [
          leader("🎁 Найщедріше серце", given["ranking"]) { |total| "#{number(total)} роздано" },
          leader("💸 Найбільше витрачено", section["spent"]) { |total| number(total) },
          rps(section["rps"].first)
        ],
        (top_days("Найщедріші дні:", given) if given["total"].positive?),
        ([ month_line(given) ] if given["total"].positive?)
      )
    end

    # " (з травня, разом із чатом «ROZPACH»)"
    def points_scope(section, given)
      others = Chat.where(id: section.fetch("chat_ids") - [ @chat.id ]).order(:id).pluck(:title)
      notes = [
        since_note(given["since"]),
        ("разом із чатом #{others.map { |title| "«#{escape(title)}»" }.join(', ')}" if others.any?)
      ].compact
      " (#{notes.join(', ')})" if notes.any?
    end

    def rps(row)
      return unless row && row["wins"].positive?

      "✂️ Камінь-ножиці-папір: #{name(row['user_id'])}, #{count(row['wins'], 'перемога', 'перемоги', 'перемог')} " \
        "і #{count(row['losses'], 'поразка', 'поразки', 'поразок')}"
    end

    # A caption and the forwarded message for each, the strongest last; the
    # heading goes on the first caption.
    def pointed_messages(key, heading)
      rows = @data.fetch("points").fetch(key)
      rows.each_with_index.to_a.reverse.flat_map do |row, index|
        caption = "#{yield(index)} #{name(row['user_id'])}, #{signed(row['total'])} від #{count(row['givers'], 'людини', 'людей', 'людей')}"
        caption = "#{format(heading, rows.size)}\n\n#{caption}" if index == rows.size - 1
        [ caption, forward(row, gone: POINTS_LEFT) ]
      end
    end

    # Like pointed_messages, but with half the pause between them; a run of
    # messages is forwarded whole.
    def funniest
      rows = @data.fetch("funniest")
      rows.each_with_index.to_a.reverse.flat_map do |row, index|
        heading = "😂 <b>Топ-#{rows.size} найсмішніших повідомлень року</b>#{since(@data['funniest_since'])}" if index == rows.size - 1
        caption = blocks([ heading ], [ "#{index + 1}. #{author(row)}" ])
        caption = { "text" => caption, "quick" => true } unless heading
        [ caption, *row["messages"].map { |message| forward({ **message, "chat_id" => row["chat_id"] }, gone: LAUGHS_LEFT) } ]
      end
    end

    # A member, or the name Telegram showed for someone the bot can't tell.
    def author(row)
      row["user_id"] ? name(row["user_id"]) : escape(row["author_name"] || "Хтось")
    end

    def forward(row, gone:)
      {
        "forward" => {
          "chat_id" => telegram_chat_ids.fetch(row["chat_id"]),
          "message_id" => row["telegram_message_id"],
          "text" => row["text"]&.truncate(QUOTE_LIMIT),
          "gone" => gone
        }
      }
    end

    def titles
      rows = @data.fetch("titles").index_by { |row| row["code"] }
      lines = TITLES.filter_map do |code, (icon, title, value)|
        next unless (row = rows[code])

        note = since(@data["messages_since"]) if code == "talker"
        note = " (#{row['periods'].map { |days| days.map { |day| date(day) }.join(' – ') }.join(', ')})" if row["periods"]
        "#{icon} #{title}: #{row['user_ids'].map { |user_id| name(user_id) }.join(', ')}, #{value.call(row['value'])}#{note}"
      end
      blocks([ "🎭 <b>Окремі відзнаки</b>" ], lines) if lines.any?
    end

    def gatos
      section = @data.fetch("gatos")
      return if section["total"].zero?

      record = section["record_day"]
      weekday = section["busiest_weekday"]
      blocks(
        [ "💩 <b>Гатіння</b>", "Разом: #{number(section['total'])}, це #{number((section['total'].to_f / days).round(1))} на день" ],
        top_days("Найгатючіші дні:", section),
        [
          month_line(section),
          "День тижня: #{WEEKDAYS.fetch(weekday['weekday'] - 1)} (#{number(weekday['total'])})",
          "Година пік: #{hour(section)}",
          "Рекорд за день: #{name(record['user_id'])}, #{number(record['total'])} (#{date(record['date'])})"
        ]
      )
    end

    def gato_words
      section = @data.fetch("gato_words")
      return if section["top"].empty?

      members = section["members"]
      most = members.map { |row| row["different"] }.max
      richest = members.select { |row| row["different"] == most }
      blocks(
        [ "📖 <b>Словник гатуна</b>", "Різних слів за рік: #{number(section['different'])}" ],
        [ "Найпопулярніші:", *section["top"].map.with_index(1) { |row, place| "#{place}. #{escape(row['word'])}: #{number(row['total'])}" } ],
        ([ "Улюблене слово:", *members.map { |row| "#{name(row['user_id'])}: «#{escape(row['favourite'])}», #{row['share']}% гатінь" } ] if members.any?),
        ([ "🎓 Найбагатший словник: #{richest.map { |row| name(row['user_id']) }.join(', ')}, #{different_words(most)}" ] if members.any?)
      )
    end

    # How much of the year the recap covers.
    def days
      last = [ Time.zone.parse(@data.fetch("built_at")).to_date, Date.new(@year, 12, 31) ].min
      last.yday
    end

    # Everyone but Гатун року, the fewest gatos first: an image and a text
    # card each.
    def cards
      @data.fetch("members").reject { |member| winner?(member) }.reverse
        .flat_map { |member| [ image_card(member), card(member) ] }
    end

    def card(member)
      record = member["gato_record"]
      [
        "🚽 <b>#{full_mention(member['user_id'])}, твій #{@year}</b>",
        "Гатінь: #{number(member['gatos'])}#{", рекорд #{record['total']} за день (#{date(record['date'])})" if record}",
        ("Найдовша серія гатінь: #{count(member['gato_streak'], 'день', 'дні', 'днів')}" if member["gato_streak"] > 1),
        "Кав: #{number(member['coffee'])}",
        "Підходів: #{number(member['push_ups'])}",
        "Жмихкоїни: #{signed(member['points'])}",
        *jokes(member)
      ].compact.join("\n")
    end

    def jokes(member)
      [
        ("🔥 #{escape(member['roast'])}" if member["roast"]),
        ("🔮 Гороскоп на #{@year + 1}: #{escape(member['horoscope'])}" if member["horoscope"])
      ].compact
    end

    # What YearRecapCard draws, names resolved now: the job that sends it
    # draws it later.
    def image_card(member)
      user = users.fetch(member["user_id"])
      {
        "card" => {
          "recap" => "gatylnia",
          "name" => [ @chat.member_names.name(user), ("@#{user.username}" if user.username.present?) ].compact.join(" · "),
          "telegram_id" => user.telegram_id,
          "year" => @year,
          "winner" => winner?(member),
          "gato_record" => member.dig("gato_record", "total").to_i,
          **member.slice("title", "gatos", "gato_months", "gato_streak", "coffee", "push_ups", "points")
        }
      }
    end

    # The drum roll, the winner (or everyone tied for it), and their image
    # cards.
    def gatun_of_the_year
      ids = @data.fetch("winner_ids")
      return [] if ids.empty?

      best = @data.fetch("gatos").fetch("ranking").first["total"]
      winners = @data.fetch("members").select { |member| winner?(member) }
      [
        "🥁 А тепер головне…",
        blocks(
          [ "🏆💩 <b>ГАТУН РОКУ #{@year}: #{ids.map { |user_id| full_mention(user_id) }.join(', ')}</b>" ],
          [ "#{count(best, 'гатіння', 'гатіння', 'гатінь')}. Унітаз пишається #{ids.one? ? 'тобою' : 'вами'}." ],
          *winners.map { |member| jokes(member) }
        ),
        *winners.map { |member| image_card(member) }
      ]
    end

    def announcement
      return unless Zhmykhcoins::Announcement.due?(@year)

      winners = @data.fetch("winner_ids").map { |user_id| @chat.member_names.name(users.fetch(user_id)) }
      Zhmykhcoins::Announcement.new(chat: @chat, winners: winners).part
    end

    def winner?(member)
      @data.fetch("winner_ids").include?(member["user_id"])
    end

    # Groups of lines with a blank line between; nil lines and empty groups
    # are dropped.
    def blocks(*groups)
      groups.map { |lines| Array(lines).compact }.reject(&:empty?).map { |lines| lines.join("\n") }.join("\n\n")
    end

    def ranking(rows)
      rows.each_with_index.map do |row, index|
        "#{index + 1}. #{name(row['user_id'])}: #{block_given? ? yield(row['total']) : number(row['total'])}"
      end
    end

    def leader(title, rows)
      "#{title}: #{name(rows.first['user_id'])}, #{yield(rows.first['total'])}" if rows.any?
    end

    def top_days(heading, section)
      [ heading, *section["top_days"].each_with_index.map { |day, index| "#{index + 1}. #{date(day['date'])}: #{number(day['total'])}" } ]
    end

    def month_line(section)
      month = section["busiest_month"]
      "Місяць: #{MONTHS.fetch(month['month'] - 1)} (#{number(month['total'])})"
    end

    # "10:00–11:00"
    def hour(section)
      hour = section["busiest_hour"]["hour"]
      format("%02d:00–%02d:00", hour, (hour + 1) % 24)
    end

    # " (з 12 жовтня)" when it wasn't counted from the start of the year.
    def since(day)
      note = since_note(day)
      " (#{note})" if note
    end

    def since_note(day)
      "з #{date(day)}" if day && Date.iso8601(day).month > 1
    end

    def date(day)
      day = Date.iso8601(day)
      "#{day.day} #{MONTHS_OF.fetch(day.month - 1)}"
    end

    def signed(amount)
      "#{'+' if amount.positive?}#{number(amount)}"
    end

    def cups(total) = count(total, "кава", "кави", "кав")

    def places(rows) = rows.each.with_index(1).map { |row, place| "#{place}. #{name(row['user_id'])} — #{number(row['total'])}" }

    def times(total) = count(total, "раз", "рази", "разів")

    def messages_count(total) = count(total, "повідомлення", "повідомлення", "повідомлень")

    def different_words(total) = count(total, "різне слово", "різні слова", "різних слів")

    def sets(total) = count(total, "підхід", "підходи", "підходів")

    def count(...) = self.class.count(...)

    def number(value) = self.class.number(value)

    # Only cards and Гатун року notify the member.
    def mention(user_id)
      user = users.fetch(user_id)
      Camerton::Formatting.mention(user, @chat.member_names.name(user))
    end

    # "Боря (@artem)"; without a username the mention shows the name itself.
    def full_mention(user_id)
      users.fetch(user_id).username.present? ? "#{name(user_id)} (#{mention(user_id)})" : mention(user_id)
    end

    def name(user_id)
      escape(@chat.member_names.name(users.fetch(user_id)))
    end

    def escape(text)
      ERB::Util.html_escape(text)
    end

    # Everyone in the data: the points can include members of another chat.
    def users
      @users ||= User.where(id: user_ids(@data).uniq).index_by(&:id)
    end

    def user_ids(node)
      case node
      when Hash then node.flat_map { |key, value| key.in?(%w[user_id user_ids winner_ids from to]) ? Array(value) : user_ids(value) }
      when Array then node.flat_map { |value| user_ids(value) }
      else []
      end
    end

    def telegram_chat_ids
      @telegram_chat_ids ||= Chat.where(id: [ *@data.fetch("points").fetch("chat_ids"), @data.dig("mathcore", "prayer", "chat_id") ].compact).pluck(:id, :telegram_id).to_h
    end
  end
end
