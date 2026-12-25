module Gatylnia
  # The numbers behind the гатильня's year recap, as plain JSON like
  # Camerton::YearRecapBuilder's: gatos, the words they were logged
  # with, coffee, push-ups, жмихкоїни, a few extra titles and a row per member.
  # Ids only, no names.
  #
  # The year is the Kyiv calendar year up to `now`. Жмихкоїни are added up
  # over points_chats: the same people also give them in another chat, and laugh
  # there, so the funniest messages come from all of them too. Everything
  # else is the chat's own.
  #
  # "insults" (who called whom мразь, тварь, гнида or скотина) and "mathcore" (who
  # mentions маткор) are YearRecapWord's: the part counted by hand is kept in
  # the chat's YearRecap, and every run adds the messages since. They cover
  # points_chats too.
  #
  # A fixed number of queries: the year's rows (a few thousand at most) are
  # loaded once and counted here.
  class YearRecapBuilder
    # A gato logged this soon after the same member's previous one is them
    # catching up on ones they forgot: it counts, but its time means nothing.
    CATCH_UP = 10.minutes
    NIGHT = 0..5
    TOP_MESSAGES = 3
    FUNNIEST = 5
    # A member with fewer gatos, coffees and push-up sets than this all year
    # gets no card.
    MIN_FOR_CARD = 10
    # The animals and cattle of real life ("тварин", "тваринний", "скота")
    # aren't meant.
    INSULTS = {
      "твар" => /(?<![[:alpha:]])твар(?!ин(?:ам|ах|н|(?![[:alpha:]])))/i,
      "мраз" => /(?<![[:alpha:]])мраз/i,
      "гнид" => /(?<![[:alpha:]])гнид/i,
      "скот" => /(?<![[:alpha:]])(?:скотин|скот(?![[:alpha:]]))/i
    }.freeze
    INSULTS_TO_ALL = /(?<![[:alpha:]])(?:тварі|мразі|гниди)(?![[:alpha:]])/i
    # Not the start of someone's username.
    MATHCORE = { "мат[тч]?[ -]?кор|math ?-?core" => /мат[тч]?[ -]?кор|math ?-?core(?!nko)/i }.freeze

    def initialize(chat:, year:, points_chats: [ chat ], now: Time.current)
      @chat = chat
      @points_chats = points_chats
      @year = year
      @now = now
      start = Time.zone.local(year)
      @range = start..[ start.end_of_year, now ].min
    end

    def call
      {
        "year" => @year,
        "built_at" => @now.iso8601,
        "gatos" => { **gato_timeline.to_h, "record_day" => gato_timeline.record_day },
        "gato_words" => GatoWords.new(gato_rows.map { |user_id, _at, message| [ user_id, message ] }).to_h,
        "coffee" => activity_section("coffee"),
        "push_ups" => activity_section("push_ups"),
        "points" => points,
        # Recorded since May 2026 only, so "most messages" needs the date.
        "messages_since" => own_messages.minimum(:created_at)&.in_time_zone&.to_date&.iso8601,
        "titles" => titles,
        "funniest" => laughter.top(FUNNIEST),
        "funniest_since" => laughter.since,
        "insults" => word("insults", INSULTS, plural: INSULTS_TO_ALL),
        "mathcore" => word("mathcore", MATHCORE),
        "winner_ids" => winner_ids,
        "members" => members
      }
    end

    private

    def word(key, stems, plural: nil)
      @saved ||= YearRecap.find_by(chat: @chat, year: @year)&.data.to_h
      YearRecapWord.new(saved: @saved[key], chats: @points_chats, range: @range, stems: stems, plural: plural).to_h
    end

    def gato_rows
      @gato_rows ||= @chat.entries.where(created_at: @range).order(:created_at, :id).pluck(:user_id, :created_at, :message)
    end

    def gatos
      @gatos ||= events(gato_rows.map { |row| row.first(2) })
    end

    def gato_timeline
      @gato_timeline ||= Timeline.new(gatos, timed: timed_gatos)
    end

    def timed_gatos
      @timed_gatos ||= gatos.group_by(&:user_id).flat_map do |_user_id, own|
        own.first(1) + own.each_cons(2).filter_map { |previous, gato| gato if gato.at - previous.at >= CATCH_UP }
      end
    end

    def activities
      @activities ||= @chat.activities.where(occurred_at: @range).pluck(:kind, :user_id, :occurred_at, :amount)
        .group_by(&:first).transform_values { |rows| events(rows.map { |row| row.drop(1) }) }
    end

    def activity_section(kind)
      timeline = Timeline.new(activities.fetch(kind, []))
      { **timeline.to_h, "record_day" => timeline.record_day }
    end

    def events(rows)
      rows.map { |user_id, at, amount = 1| Timeline::Event.new(user_id: user_id, at: at, amount: amount) }
    end

    def points
      given = gifts.select { |gift| gift.amount.positive? }
      {
        "chat_ids" => @points_chats.map(&:id),
        # What members gave each other, by giver: how much and when.
        "given" => Timeline.new(given.map { |gift| Timeline::Event.new(user_id: gift.giver_id, at: gift.at, amount: gift.amount) }).to_h,
        "changes" => ranked(point_rows.group_by { |row| row[:user_id] }.transform_values { |rows| rows.sum { |row| row[:amount] } }),
        "spent" => ranked(spent),
        "rps" => rps,
        "top_messages" => messages.select { |row| row["total"].positive? }.min_by(TOP_MESSAGES) { |row| message_order(row) },
        "bottom_messages" => messages.select { |row| row["total"].negative? }.min_by(TOP_MESSAGES) { |row| message_order(row) }
      }
    end

    def gifts
      @gifts ||= PointGifts.new(chats: @points_chats, range: @range).all
    end

    def point_rows
      @point_rows ||= Point.where(chat: @points_chats, created_at: @range)
        .pluck(:id, :user_id, :amount, :reason, :activity_id)
        .map { |row| %i[id user_id amount reason activity_id].zip(row).to_h }
    end

    def rps_rows
      point_rows.select { |row| row[:reason].to_s.start_with?("RPS: ") && gift_ids.exclude?(row[:id]) }
    end

    # Purchases: what's left of the minuses once gifts, RPS and the fourth
    # coffee are out.
    def spent
      (point_rows - rps_rows)
        .select { |row| row[:amount].negative? && row[:activity_id].nil? && gift_ids.exclude?(row[:id]) }
        .group_by { |row| row[:user_id] }.transform_values { |rows| -rows.sum { |row| row[:amount] } }
    end

    def gift_ids
      @gift_ids ||= gifts.to_set(&:point_id)
    end

    # Draws aren't recorded.
    def rps
      rps_rows.group_by { |row| row[:user_id] }.map do |user_id, rows|
        wins = rows.count { |row| row[:amount].positive? }
        { "user_id" => user_id, "wins" => wins, "losses" => rows.size - wins }
      end.sort_by { |row| [ -row["wins"], row["losses"], row["user_id"] ] }
    end

    # Each replied-to message with what it got in total.
    def messages
      @messages ||= gifts.select(&:message_id).group_by { |gift| [ gift.chat_id, gift.message_id ] }
        .map do |(chat_id, message_id), own|
          {
            "chat_id" => chat_id,
            "telegram_message_id" => message_id,
            "user_id" => own.first.receiver_id,
            "total" => own.sum(&:amount),
            "givers" => own.map(&:giver_id).uniq.size,
            "text" => own.filter_map(&:text).first
          }
        end
    end

    # The furthest from zero first; on a tie, the one more members agreed on.
    def message_order(row)
      [ -row["total"].abs, -row["givers"], row["chat_id"], row["telegram_message_id"] ]
    end

    def laughter
      @laughter ||= Laughter.new(chats: @points_chats, range: @range)
    end

    # One-line titles, each with everyone tied for the best value; one with
    # nobody in the running is left out.
    def titles
      by_member = own_messages.group(:user_id)
      {
        "night_gato" => timed_gatos.select { |gato| NIGHT.cover?(gato.at.in_time_zone.hour) }.map(&:user_id).tally,
        "gato_streak" => gatos_by_user.transform_values { |own| longest_streak(own) }.select { |_user_id, days| days > 1 },
        "gato_break" => gatos_by_user.transform_values { |own| longest_break(own) }.select { |_user_id, days| days > 1 },
        "talker" => by_member.count,
        "most_reactions" => by_member.sum(Arel.sql(REACTIONS_SQL)).transform_values(&:to_i).select { |_user_id, count| count.positive? }
      }.filter_map do |code, values|
        next if values.empty?

        best = values.values.max
        user_ids = values.select { |_user_id, value| value == best }.keys.sort
        row = { "code" => code, "user_ids" => user_ids, "value" => best }
        # Each one's own, as [last gato before it, first after].
        row["periods"] = user_ids.map { |user_id| break_of(gatos_by_user.fetch(user_id)).map(&:iso8601) } if code == "gato_break"
        row
      end
    end

    def own_messages
      @chat.messages.user.where(created_at: @range).where.not(user_id: nil)
    end

    # Reactions on one message (MessageReactionHandler's totals).
    REACTIONS_SQL = "(SELECT COALESCE(SUM(value::integer), 0) FROM jsonb_each_text(COALESCE(messages.reactions->'totals', '{}'::jsonb)))".freeze
    private_constant :REACTIONS_SQL

    # Гатун року: whoever has the most gatos, or everyone tied for it.
    def winner_ids
      best = gatos_by_user.values.map(&:size).max
      gatos_by_user.select { |_user_id, own| own.size == best }.keys.sort
    end

    # A row per member active enough for a card, most gatos first.
    def members
      rows = (gatos + activities.values.flatten).map(&:user_id).uniq.map do |user_id|
        own = gatos_by_user.fetch(user_id, [])
        {
          "user_id" => user_id,
          "gatos" => own.size,
          "gato_months" => gato_months(own),
          "gato_record" => Timeline.new(timed_gatos.select { |gato| gato.user_id == user_id }).record_day&.except("user_id"),
          "gato_streak" => longest_streak(own),
          "coffee" => activity_total("coffee", user_id),
          "push_ups" => activity_total("push_ups", user_id),
          "points" => point_rows.sum { |row| row[:user_id] == user_id ? row[:amount] : 0 }
        }
      end
      rows.select { |row| row.values_at("gatos", "coffee", "push_ups").sum >= MIN_FOR_CARD }
        .sort_by { |row| [ -row["gatos"], row["user_id"] ] }
    end

    # How many in each month: [January, ..., December].
    def gato_months(own)
      tally = own.map { |gato| gato.day.month }.tally
      (1..12).map { |month| tally.fetch(month, 0) }
    end

    def activity_total(kind, user_id)
      activities.fetch(kind, []).sum { |event| event.user_id == user_id ? event.amount : 0 }
    end

    def gatos_by_user
      @gatos_by_user ||= gatos.group_by(&:user_id)
    end

    # The most Kyiv days in a row with a gato.
    def longest_streak(own)
      own.map(&:day).uniq.slice_when { |day, following| following != day + 1 }.map(&:size).max || 0
    end

    # The most Kyiv days between two gatos in a row.
    def longest_break(own)
      day, following = break_of(own)
      day ? (following - day).to_i : 0
    end

    # The days of those two, the earlier break on a tie.
    def break_of(own)
      own.map(&:day).each_cons(2).max_by { |day, following| [ following - day, -day.jd ] }
    end

    def ranked(totals)
      totals.map { |user_id, total| { "user_id" => user_id, "total" => total } }
        .sort_by { |row| [ -row["total"], row["user_id"] ] }
    end
  end
end
