require "erb"

module Gatylnia
  # The гатильня year recap's messages, in the order they go out, as Telegram
  # HTML: intro, push-ups, coffee, жмихкоїни with the messages that got and
  # lost the most (forwarded), titles, gatos, a card per member, and Гатун
  # року last. A section with nothing in it is left out. `data` is
  # YearRecapBuilder's; `chat` is the chat it was built from, whose members'
  # names and pseudonyms are used. Four queries however long the recap is.
  #
  # Who leads in gatos is kept for the end: the gato section and the cards
  # don't say how many anyone has.
  class YearRecapMessages
    MONTHS = Camerton::Stats::MONTHS
    # "14 червня", "з травня"
    MONTHS_OF = TelegramExport::HtmlParser::MONTHS
    WEEKDAYS = %w[понеділок вівторок середа четвер пʼятниця субота неділя].freeze
    MEDALS = %w[🥇 🥈 🥉].freeze
    # A member who did less than this all year gets no card.
    MIN_FOR_CARD = 10
    # Of a deleted message quoted instead of forwarded.
    QUOTE_LIMIT = 1000

    # code => [icon, title, what the value means]
    TITLES = {
      "talker" => [ "🗣", "Балакун року", ->(value) { count(value, "повідомлення", "повідомлення", "повідомлень") } ],
      "most_reactions" => [ "❤️", "Улюбленець реакцій", ->(value) { count(value, "реакція", "реакції", "реакцій") } ],
      "night_gato" => [ "🌙", "Нічний гатун", ->(value) { count(value, "нічне гатіння", "нічні гатіння", "нічних гатінь") } ],
      "gato_streak" => [ "🔥", "Найдовша серія", ->(value) { "#{count(value, 'день', 'дні', 'днів')} поспіль" } ],
      "gato_break" => [ "🌵", "Найдовша перерва", ->(value) { count(value, "день", "дні", "днів") } ]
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

    # [{ "text" => html } or { "forward" => { chat_id, message_id, text } }, ...],
    # ready for YearRecapDelivery#parts.
    def parts
      [
        "🚽 Гатильня-#{@year}: підсумки року. Сідайте зручніше, ви це вмієте.",
        push_ups,
        coffee,
        points,
        *pointed_messages("top_messages", "📈 <b>Топ-%d повідомлення року</b>") { |index| MEDALS.fetch(index) },
        *pointed_messages("bottom_messages", "📉 <b>Антитоп-%d</b>") { |index| "#{index + 1}." },
        titles,
        gatos,
        *cards,
        *gatun_of_the_year
      ].compact.map { |part| part.is_a?(Hash) ? part : { "text" => part } }
    end

    private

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
        [ caption, forward(row) ]
      end
    end

    def forward(row)
      {
        "forward" => {
          "chat_id" => telegram_chat_ids.fetch(row["chat_id"]),
          "message_id" => row["telegram_message_id"],
          "text" => row["text"]&.truncate(QUOTE_LIMIT)
        }
      }
    end

    def titles
      rows = @data.fetch("titles").index_by { |row| row["code"] }
      lines = TITLES.filter_map do |code, (icon, title, value)|
        next unless (row = rows[code])

        note = since(@data["messages_since"]) if code == "talker"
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

    # How much of the year the recap covers.
    def days
      last = [ Time.zone.parse(@data.fetch("built_at")).to_date, Date.new(@year, 12, 31) ].min
      last.yday
    end

    # In the names' order: the data's is by gatos, which would give away the
    # end.
    def cards
      @data.fetch("members")
        .select { |member| member.values_at("gatos", "coffee", "push_ups").sum >= MIN_FOR_CARD }
        .sort_by { |member| name(member["user_id"]) }
        .map { |member| card(member) }
    end

    def card(member)
      record = member["gato_record"]
      [
        "🚽 <b>#{mention(member['user_id'])}, твій #{@year}</b>",
        ("Рекорд гатінь за день: #{record['total']} (#{date(record['date'])})" if record),
        ("Найдовша серія: #{count(member['gato_streak'], 'день', 'дні', 'днів')}" if member["gato_streak"] > 1),
        "Кав: #{number(member['coffee'])}",
        "Підходів: #{number(member['push_ups'])}",
        "Жмихкоїни: #{signed(member['points'])}"
      ].compact.join("\n")
    end

    # Everyone below first place, from the last up, then the winner (or
    # everyone tied for it) in the recap's last message.
    def gatun_of_the_year
      ranking = @data.fetch("gatos").fetch("ranking")
      return [] if ranking.empty?

      best = ranking.first["total"]
      winners, others = ranking.partition { |row| row["total"] == best }
      countdown = others.each_with_index.map { |row, index| "#{winners.size + index + 1}. #{name(row['user_id'])}: #{number(row['total'])}" }.reverse
      names = winners.map { |row| mention(row["user_id"]) }.join(", ")
      [
        blocks([ "🥁 А тепер головне. <b>Гатун року</b>" ], countdown),
        "🏆💩 <b>ГАТУН РОКУ #{@year}: #{names}</b>\n\n" \
          "#{count(best, 'гатіння', 'гатіння', 'гатінь')}. Унітаз пишається #{winners.one? ? 'тобою' : 'вами'}."
      ]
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

    def sets(total) = count(total, "підхід", "підходи", "підходів")

    def count(...) = self.class.count(...)

    def number(value) = self.class.number(value)

    # Only cards and Гатун року notify the member.
    def mention(user_id)
      user = users.fetch(user_id)
      Camerton::Formatting.mention(user, @chat.member_names.name(user))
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
      when Hash then node.flat_map { |key, value| key.in?(%w[user_id user_ids]) ? Array(value) : user_ids(value) }
      when Array then node.flat_map { |value| user_ids(value) }
      else []
      end
    end

    def telegram_chat_ids
      @telegram_chat_ids ||= Chat.where(id: @data.fetch("points").fetch("chat_ids")).pluck(:id, :telegram_id).to_h
    end
  end
end
