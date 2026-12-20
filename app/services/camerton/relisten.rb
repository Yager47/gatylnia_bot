require "erb"

module Camerton
  # "@bot що (шо) переслухати [альбоми|пісні] [жанр або артист]": 10 releases
  # picked at random from those a member scored 8 to 10 in this chat (all of
  # them when there are 10 or fewer), optionally only albums or songs and
  # only those whose Discogs genre or style or artist contains the text (as
  # in "що послухати"), shown best score first. Each name links to its
  # latest share here (or its platform, for one only in a ratings import),
  # with its Discogs year, as in "мої оцінки <артист>", so the text is
  # Telegram HTML. The member's ids (a few hundred at most) are shuffled in
  # Ruby and shown ten to a page: an injectable Random keeps it testable,
  # which ORDER BY RANDOM() isn't, and the same seed gives the same shuffle,
  # so the Ще button (ListPages) pages through one order. A page past the
  # last clamps to it. Only the asker's own list, so it names nobody. Three
  # queries; one with none.
  class Relisten
    SCORES = 8..10
    SHOWN = 10

    # kind: "album" or "song", or nil for both; query: any text, matched as a
    # substring of the genres, styles and artist. page: 0 for the first ten.
    def initialize(chat:, user:, kind: nil, query: nil, random: Random.new, page: 0)
      @chat = chat
      @user = user
      @kind = kind
      @query = query
      @random = random
      @requested_page = page
    end

    # Telegram HTML.
    def text
      return nothing_found if rows.empty?

      # sort_by isn't stable: the index keeps the random order on a tied score.
      picked = shuffled.drop(page * SHOWN).first(SHOWN).each_with_index.sort_by { |(_, score), index| [ -score, index ] }.map(&:first)
      releases = Release.where(id: picked.map(&:first)).index_by(&:id)
      shares = latest_shares(picked.map(&:first)).index_by(&:release_id)

      lines = picked.each_with_index.map do |(release_id, score), index|
        "#{page * SHOWN + index + 1}. #{name(releases.fetch(release_id), shares[release_id])} · #{Formatting.score(score)}"
      end
      [ "🔁 Що переслухати#{filter_label}: #{summary(rows.size)}", "", *lines, *Formatting.page_footer(page, pages, rows.size) ].join("\n")
    end

    def pages
      [ (rows.size + SHOWN - 1) / SHOWN, 1 ].max
    end

    # The page shown: the one asked for, at most the last.
    def page
      @requested_page.clamp(0, pages - 1)
    end

    private

    # [[release id, score], ...] in id order, so a seed always shuffles them the same way.
    def rows
      @rows ||= reviews.order(:release_id).pluck(:release_id, :score)
    end

    def shuffled
      @shuffled ||= rows.shuffle(random: @random)
    end

    # "3 релізи з оцінкою 8–10", or "10 випадкових релізів із 37 …" when picked.
    def summary(count)
      return "#{SHOWN} випадкових #{ArtistScores::NOUNS.fetch(@kind).last} із #{count} з оцінкою 8–10" if count > SHOWN

      "#{Plural.count(count, *ArtistScores::NOUNS.fetch(@kind))} з оцінкою 8–10"
    end

    def nothing_found
      nouns = ArtistScores::NOUNS.fetch(@kind).last
      return "🔁 Ще нема #{nouns} з оцінкою 8–10." unless @query

      "🔁 Нема #{nouns} з жанром чи артистом «#{ERB::Util.html_escape(@query)}» з оцінкою 8–10."
    end

    # " (альбоми, jazz)", or nothing without filters.
    def filter_label
      parts = [ ToListen::KIND_LABELS[@kind], @query && ERB::Util.html_escape(@query) ].compact
      parts.any? ? " (#{parts.join(', ')})" : ""
    end

    def reviews
      reviews = Review.where(chat: @chat, user: @user, score: SCORES)
      reviews = reviews.where(release_id: matching_releases.select(:id)) if @kind || @query
      reviews
    end

    def matching_releases
      Release.matching(kind: @kind, query: @query)
    end

    # Only the name is a link; the year sits after it.
    def name(release, share)
      link = Formatting.link(release, (share && Formatting.message_url(share, @chat)) || release.url)
      release.year ? "#{link}, #{release.year}" : link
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
