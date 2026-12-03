require "erb"

module Camerton
  # "@bot оцінки [альбоми|пісні] <артист>": every release (or only albums or
  # songs) in the chat by an artist matching
  # the text (Release.with_artist) that has at least one score, best average
  # first, with its Discogs year when known and how many scores it has. Each
  # name links to its latest share (or YouTube Music, as in "що послухати"),
  # so the text is Telegram HTML. The header's average is the mean of the
  # releases' averages, so one much-reviewed release doesn't outweigh the
  # rest. Up to 90 releases, 30 to a message, so a prolific artist gets at
  # most three messages in a row. Four queries however many releases match;
  # one when none do.
  class ArtistScores
    SHOWN = 90
    # Keeps each message well under Telegram's 4096 characters.
    PER_MESSAGE = 30
    # The counted noun: one, few, many (Plural.count's forms).
    NOUNS = {
      nil => %w[реліз релізи релізів],
      "album" => %w[альбом альбоми альбомів],
      "song" => %w[пісня пісні пісень]
    }.freeze

    # kind: "album" or "song", or nil for both.
    def initialize(chat:, artist:, kind: nil)
      @chat = chat
      @artist = artist
      @kind = kind
    end

    # Telegram HTML, one string per message: the header opens the first, and
    # "…і ще N" closes the last when more than 90 match.
    def messages
      count, average = summary
      return [ "🎤 Не знайшов оцінених #{NOUNS.fetch(@kind).last} артиста «#{query}»." ] if count.zero?

      rows = scored_releases
      releases = Release.where(id: rows.map(&:first)).index_by(&:id)
      shares = latest_shares(rows.map(&:first)).index_by(&:release_id)

      lines = rows.each_with_index.map do |(release_id, release_average, scores), index|
        "#{index + 1}. #{name(releases.fetch(release_id), shares[release_id])} · " \
          "#{Formatting.score(release_average)} (#{Plural.count(scores, 'оцінка', 'оцінки', 'оцінок')})"
      end
      header = "🎤 Оцінки «#{query}»: #{Plural.count(count, *NOUNS.fetch(@kind))}, середня #{Formatting.score(average)}"
      parts = lines.each_slice(PER_MESSAGE).map { |slice| slice.join("\n") }
      parts[0] = "#{header}\n\n#{parts[0]}"
      parts[-1] += "\n…і ще #{count - SHOWN}" if count > SHOWN
      parts
    end

    private

    def query
      ERB::Util.html_escape(@artist)
    end

    # Only the name is a link; the year sits after it. Built from the release
    # already loaded, as Formatting.release_link would load it per share.
    def name(release, share)
      link = Formatting.link(release, (share && Formatting.message_url(share, @chat)) || release.url)
      release.year ? "#{link}, #{release.year}" : link
    end

    def reviews
      releases = Release.with_artist(@artist)
      releases = releases.where(kind: @kind) if @kind
      Review.where(chat: @chat).where.not(score: nil).where(release_id: releases.select(:id))
    end

    def per_release
      reviews.group(:release_id)
    end

    # [releases with a score, mean of their averages], in one query.
    def summary
      averages = per_release.select("AVG(reviews.score) AS release_average")
      count, average = Review.from(averages, :per_release).pick(Arel.sql("COUNT(*)"), Arel.sql("AVG(release_average)"))
      [ count.to_i, average ]
    end

    # [[release_id, average, count], ...], best first; ties go to more scores.
    def scored_releases
      per_release
        .order(Arel.sql("AVG(reviews.score) DESC, COUNT(*) DESC, reviews.release_id"))
        .limit(SHOWN)
        .pluck(:release_id, Arel.sql("AVG(reviews.score)"), Arel.sql("COUNT(*)"))
    end

    # The latest share of each release; a release only in a ratings import has none.
    def latest_shares(release_ids)
      @chat.release_shares.where(release_id: release_ids)
        .select("DISTINCT ON (release_shares.release_id) release_shares.*")
        .order(:release_id, shared_at: :desc, id: :desc)
        .to_a
    end
  end
end
