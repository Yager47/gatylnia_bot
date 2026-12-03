module Camerton
  # "@bot артисти": the chat's best artists by average score, among those with
  # at least two scored releases. As in "оцінки <артист>", an artist's average
  # is the mean of their releases' averages, so one much-reviewed release
  # doesn't outweigh the rest. Artists are told apart by name in any case;
  # a collaboration ("A & B") is an artist of its own. One query however many
  # reviews there are.
  class Artists
    LIMIT = 15
    MIN_RELEASES = 2

    def initialize(chat:)
      @chat = chat
    end

    def text
      rows = ranked_artists
      return "🎤 Артисти:\n\nПоки нема артистів з #{MIN_RELEASES} і більше оціненими релізами." if rows.empty?

      lines = rows.each_with_index.map do |(name, releases, average, scores), index|
        "#{index + 1}. #{name} · #{Formatting.score(average)} " \
          "(#{Plural.count(releases, 'реліз', 'релізи', 'релізів')}, #{Plural.count(scores, 'оцінка', 'оцінки', 'оцінок')})"
      end

      [ "🎤 Топ артистів (від #{MIN_RELEASES} оцінених релізів):", "", *lines ].join("\n")
    end

    private

    # [[name, scored releases, average, scores], ...], best first; ties go to
    # the artist with more releases. The name is one of its spellings.
    def ranked_artists
      per_release = Review.where(chat: @chat).where.not(score: nil)
        .joins(:release).where.not(releases: { artist: [ nil, "" ] })
        .group("reviews.release_id", "releases.artist")
        .select("releases.artist AS artist", "AVG(reviews.score) AS release_average", "COUNT(*) AS scores")

      Review.from(per_release, :per_release)
        .group(Arel.sql("LOWER(per_release.artist)"))
        .having("COUNT(*) >= ?", MIN_RELEASES)
        .order(Arel.sql("AVG(per_release.release_average) DESC, COUNT(*) DESC, LOWER(per_release.artist)"))
        .limit(LIMIT)
        .pluck(Arel.sql("MIN(per_release.artist)"), Arel.sql("COUNT(*)"),
          Arel.sql("AVG(per_release.release_average)"), Arel.sql("SUM(per_release.scores)::integer"))
    end
  end
end
