module Camerton
  # "@bot суперечливі": the releases the chat disagrees about most, by the
  # spread (population standard deviation) of their scores, among those with
  # at least three scores: with two, one 1 and one 10 would top it by luck.
  # Each line shows the lowest and highest score and the average. Two
  # queries however many reviews there are.
  class Controversial
    LIMIT = 10
    MIN_SCORES = 3

    def initialize(chat:)
      @chat = chat
    end

    def text
      rows = spread_releases
      return "⚖️ Суперечливі:\n\nПоки нема релізів з #{MIN_SCORES} і більше оцінками, де б оцінки розійшлись." if rows.empty?

      releases = Release.where(id: rows.map(&:first)).index_by(&:id)
      lines = rows.each_with_index.map do |(release_id, low, high, average, count), index|
        "#{index + 1}. #{Formatting.release(releases.fetch(release_id))} · #{low}–#{high}, " \
          "середня #{Formatting.score(average)} (#{Plural.count(count, 'оцінка', 'оцінки', 'оцінок')})"
      end

      [ "⚖️ Суперечливі (де оцінки розійшлись найбільше):", "", *lines ].join("\n")
    end

    private

    # [[release_id, min, max, average, count], ...], the widest spread first;
    # ties go to more scores. Releases everyone scored the same are left out.
    def spread_releases
      Review.where(chat: @chat).where.not(score: nil)
        .group(:release_id)
        .having("COUNT(*) >= ? AND MIN(score) < MAX(score)", MIN_SCORES)
        .order(Arel.sql("STDDEV_POP(score) DESC, COUNT(*) DESC, release_id"))
        .limit(LIMIT)
        .pluck(:release_id, Arel.sql("MIN(score)"), Arel.sql("MAX(score)"), Arel.sql("AVG(score)"), Arel.sql("COUNT(*)"))
    end
  end
end
