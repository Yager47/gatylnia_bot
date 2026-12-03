module Camerton
  # "@bot статистика": the chat's Camerton totals. A release counts once
  # whether it was shared, re-shared or only scored in a ratings import; the
  # busiest month counts shares (imports have none) in the app's time zone
  # (Kyiv). Three queries however much the chat has shared.
  class Stats
    MONTHS = %w[січень лютий березень квітень травень червень липень серпень вересень жовтень листопад грудень].freeze

    def initialize(chat:)
      @chat = chat
    end

    def text
      kinds = releases.group(:kind).count
      return "📊 Статистика Камертона:\n\nЩе нема жодного релізу." if kinds.empty?

      total = kinds.values.sum
      [ "📊 Статистика Камертона:", "", releases_line(total, kinds), *scores_lines(total), *busiest_month_line ].join("\n")
    end

    private

    # Every release shared in the chat or reviewed in it.
    def releases
      Release.where(id: @chat.release_shares.select(:release_id))
        .or(Release.where(id: Review.where(chat: @chat).select(:release_id)))
    end

    def releases_line(total, kinds)
      parts = [
        (Plural.count(kinds["album"], "альбом", "альбоми", "альбомів") if kinds["album"]),
        (Plural.count(kinds["song"], "пісня", "пісні", "пісень") if kinds["song"])
      ].compact
      "Релізів: #{total} (#{parts.join(', ')})"
    end

    def scores_lines(total)
      count, people, average, scored = Review.where(chat: @chat).where.not(score: nil)
        .pick(Arel.sql("COUNT(*)"), Arel.sql("COUNT(DISTINCT user_id)"), Arel.sql("AVG(score)"), Arel.sql("COUNT(DISTINCT release_id)"))
      return [ "Оцінок ще нема." ] if count.zero?

      [
        "Оцінок: #{count} від #{Plural.count(people, 'людини', 'людей', 'людей')}, середня #{Formatting.score(average)}",
        "Оцінено релізів: #{scored} з #{total}"
      ]
    end

    def busiest_month_line
      month_sql = ActiveRecord::Base.sanitize_sql_array(
        [ "date_trunc('month', release_shares.shared_at AT TIME ZONE 'UTC' AT TIME ZONE ?)", Time.zone.tzinfo.identifier ]
      )
      month, shares = @chat.release_shares.group(Arel.sql(month_sql))
        .order(Arel.sql("COUNT(*) DESC, #{month_sql} DESC"))
        .limit(1)
        .pluck(Arel.sql(month_sql), Arel.sql("COUNT(*)"))
        .first
      return [] unless month

      [ "Найактивніший місяць: #{MONTHS[month.month - 1]} #{month.year} (#{Plural.count(shares, 'реліз', 'релізи', 'релізів')} скинули)" ]
    end
  end
end
