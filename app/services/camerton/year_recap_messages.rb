require "erb"

module Camerton
  # The year recap's messages, in the order they go out, as Telegram HTML:
  # intro, the year in numbers, the bottom songs and albums, the awards,
  # each member's image and text cards, the top songs and albums, outro. A list or award with
  # nothing in it is left out. `data` is YearRecapBuilder's; `chat` is the
  # chat it was built from, whose members' names, pseudonyms and share links
  # are used. Five queries however long the recap is.
  class YearRecapMessages
    RANKINGS = {
      "bottom_songs" => "🗑 Дно пісень року:",
      "bottom_albums" => "🗑 Дно альбомів року:",
      "top_songs" => "🏆 Топ пісень року:",
      "top_albums" => "🏆 Топ альбомів року:"
    }.freeze

    # code => [icon, title, what the value means]
    AWARDS = {
      "sharer" => [ "🎛", "Камертон року", ->(value) { "скинуті релізи отримали в середньому #{Formatting.score(value)}" } ],
      "critic" => [ "🧐", "Критик року", ->(value) { Plural.count(value, "оцінка", "оцінки", "оцінок") } ],
      "grumbler" => [ "😤", "Буркотун року", ->(value) { "#{Plural.count(value, 'оцінка', 'оцінки', 'оцінок')} 1–3" } ],
      "turncoat" => [ "🔄", "Перевзувач року", ->(value) { "#{Plural.count(value, 'зміна', 'зміни', 'змін')} оцінки" } ],
      "archaeologist" => [ "🏺", "Археолог року", ->(value) { Plural.count(value, *Achievements::Rules::Archaeologist::NOUNS) } ]
    }.freeze

    def initialize(chat:, data:)
      @chat = chat
      @data = data
      @year = data.fetch("year")
    end

    # [{ "text" => html } or { "card" => YearRecapCard's hash }, ...],
    # ready for YearRecapDelivery#parts. Each member's image card goes just
    # before their text card.
    def parts
      [
        "🎧 Камертон-#{@year}: підсумки року. Сідайте зручніше — роздаємо «Греммі».",
        totals,
        ranking("bottom_songs"),
        ranking("bottom_albums"),
        *awards,
        *@data.fetch("members").flat_map { |member| [ image_card(member), card(member) ] },
        ranking("top_songs"),
        ranking("top_albums"),
        "🎆 З Новим #{@year + 1}-м! Слухаємо далі, камертони."
      ].compact.map { |part| part.is_a?(Hash) ? part : { "text" => part } }
    end

    private

    def totals
      totals = @data.fetch("totals")
      lines = [ "📊 #{@year} у цифрах", "" ]
      lines << "Скинули: #{Plural.count(totals['shares'], 'посилання', 'посилання', 'посилань')} — " \
        "#{Plural.count(totals['releases'], 'реліз', 'релізи', 'релізів')} " \
        "(#{Plural.count(totals['albums'], 'альбом', 'альбоми', 'альбомів')}, #{Plural.count(totals['songs'], 'пісня', 'пісні', 'пісень')})"
      lines << scores_line(totals)
      if (month = totals["busiest_month"])
        lines << "Найактивніший місяць: #{Stats::MONTHS[month['month'] - 1]} " \
          "(#{Plural.count(month['shares'], 'посилання', 'посилання', 'посилань')})"
      end
      lines.join("\n")
    end

    def scores_line(totals)
      return "Оцінок цього року не було." if totals["scores"].zero?

      "Оцінок: #{totals['scores']} від #{Plural.count(totals['people'], 'людини', 'людей', 'людей')}, " \
        "середня #{Formatting.score(totals['average'])}"
    end

    def ranking(key)
      rows = @data.fetch(key)
      return if rows.empty?

      lines = rows.each_with_index.map do |row, index|
        "#{index + 1}. #{link(row['release_id'])} · #{Formatting.score(row['average'])} " \
          "(#{Plural.count(row['scores'], 'оцінка', 'оцінки', 'оцінок')})"
      end
      [ RANKINGS.fetch(key), "", *lines ].join("\n")
    end

    def awards
      @data.fetch("awards").map do |award|
        icon, title, value = AWARDS.fetch(award["code"])
        winners = award["user_ids"].map { |user_id| mention(user_id) }.join(", ")
        "#{icon} <b>#{title}</b>: #{winners} — #{value.call(award['value'])}"
      end
    end

    # What YearRecapCard draws, names resolved now: the job that sends it
    # draws it later.
    def image_card(member)
      user = users.fetch(member["user_id"])
      {
        "card" => {
          "name" => user.username.present? ? "@#{user.username}" : @chat.member_names.name(user),
          "telegram_id" => user.telegram_id,
          "year" => @year,
          "title" => member["title"],
          "scores" => member["scores"],
          "average" => member["average"],
          "streak_days" => member.dig("longest_streak", "days"),
          "achievements" => member.dig("achievements", "count"),
          "score_counts" => member["score_counts"],
          "artist" => member.dig("top_artist", "name"),
          "styles" => member["top_styles"].pluck("name")
        }
      }
    end

    # Blocks with an empty line between; one with nothing in it is left out.
    def card(member)
      [
        [
          "🎧 #{mention(member['user_id'])} — твій #{@year}",
          "Оцінок: #{member['scores']}, середня #{Formatting.score(member['average'])}"
        ],
        highlights(member),
        [ ("🔥 #{escape(member['roast'])}" if member["roast"]) ],
        [ ("🔮 Гороскоп на #{@year + 1}: #{escape(member['horoscope'])}" if member["horoscope"]) ]
      ].map(&:compact).reject(&:empty?).map { |lines| lines.join("\n") }.join("\n\n")
    end

    def highlights(member)
      [
        *review_lines("💚 Найбільше зайшло", member["favourite"]),
        *review_lines("💔 Найменше зайшло", member["hated"]),
        artist_line(member["top_artist"]),
        styles_line(member["top_styles"]),
        streak_line(member["longest_streak"]),
        achievements_line(member["achievements"]),
        change_line(member["change_of_mind"]),
        best_share_line(member["best_share"])
      ]
    end

    def review_lines(label, review)
      return [] unless review

      line = "#{label}: #{link(review['release_id'])} — #{review['score']}"
      review["summary"].present? ? [ line, "<i>«#{escape(review['summary'])}»</i>" ] : [ line ]
    end

    def artist_line(artist)
      return unless artist

      "🎤 Артист року: #{escape(artist['name'])} " \
        "(#{Plural.count(artist['scores'], 'оцінка', 'оцінки', 'оцінок')}, середня #{Formatting.score(artist['average'])})"
    end

    def styles_line(styles)
      "🎼 Стилі: #{styles.map { |style| escape(style['name']) }.join(', ')}" if styles.any?
    end

    def streak_line(streak)
      return unless streak

      dates = [ streak["from"], streak["to"] ].map { |day| Date.iso8601(day).strftime("%d.%m") }.join("–")
      "🔥 Найдовша серія: #{Plural.count(streak['days'], 'день', 'дні', 'днів')} (#{dates})"
    end

    def achievements_line(achievements)
      return unless achievements

      rarest = Achievements::RULES.find { |rule| rule.code == achievements["rarest_code"] }
      "🏆 Ачівок: #{achievements['count']}#{", найрідкісніша — «#{rarest.title}»" if rarest}"
    end

    def change_line(change)
      "🔄 Найбільше передумування: #{link(change['release_id'])} #{change['from']} → #{change['to']}" if change
    end

    def best_share_line(share)
      "🎛 Найкращий твій реліз: #{link(share['release_id'])} — #{Formatting.score(share['average'])} від інших" if share
    end

    # The release linked to its latest share in the chat, or to its platform
    # when it was never shared there.
    def link(release_id)
      share = latest_shares[release_id]
      share ? Formatting.release_link(share, @chat) : Formatting.platform_link(releases.fetch(release_id))
    end

    def mention(user_id)
      user = users.fetch(user_id)
      Formatting.mention(user, @chat.member_names.name(user))
    end

    def escape(text)
      ERB::Util.html_escape(text)
    end

    def release_ids
      @release_ids ||= [
        *RANKINGS.keys.flat_map { |key| @data.fetch(key).pluck("release_id") },
        *@data.fetch("members").flat_map do |member|
          member.values_at("favourite", "hated", "change_of_mind", "best_share").compact.pluck("release_id")
        end
      ].uniq
    end

    def releases
      @releases ||= Release.where(id: release_ids).index_by(&:id)
    end

    # release_id => its latest share in the chat, release preloaded.
    def latest_shares
      @latest_shares ||= @chat.release_shares.where(release_id: release_ids).includes(:release)
        .order(:shared_at, :id).index_by(&:release_id)
    end

    def users
      @users ||= User.where(id: [ *@data.fetch("members").pluck("user_id"), *@data.fetch("awards").flat_map { |award| award["user_ids"] } ].uniq)
        .index_by(&:id)
    end
  end
end
