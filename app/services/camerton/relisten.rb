module Camerton
  # "@bot що (шо) переслухати [альбоми|пісні]": 10 releases picked at random
  # from those a member scored 8 to 10 in this chat (all of them when there
  # are 10 or fewer), optionally only albums or songs, shown best score
  # first. Each name links to its latest share here (or its platform, for
  # one only in a ratings import), with its Discogs year, as in "мої оцінки
  # <артист>", so the text is Telegram HTML. The pick is made in Ruby from
  # the member's ids (a few hundred at most): an injectable Random keeps it
  # testable, which ORDER BY RANDOM() isn't. Only the asker's own list, so
  # it names nobody. Three queries; one with none.
  class Relisten
    SCORES = 8..10
    SHOWN = 10

    # kind: "album" or "song", or nil for both.
    def initialize(chat:, user:, kind: nil, random: Random.new)
      @chat = chat
      @user = user
      @kind = kind
      @random = random
    end

    # Telegram HTML.
    def text
      rows = reviews.pluck(:release_id, :score)
      return "🔁 Ще нема #{ArtistScores::NOUNS.fetch(@kind).last} з оцінкою 8–10." if rows.empty?

      # sort_by isn't stable: the index keeps the random order on a tied score.
      picked = rows.sample(SHOWN, random: @random).each_with_index.sort_by { |(_, score), index| [ -score, index ] }.map(&:first)
      releases = Release.where(id: picked.map(&:first)).index_by(&:id)
      shares = latest_shares(picked.map(&:first)).index_by(&:release_id)

      lines = picked.each_with_index.map do |(release_id, score), index|
        "#{index + 1}. #{name(releases.fetch(release_id), shares[release_id])} · #{Formatting.score(score)}"
      end
      [ "🔁 Що переслухати#{filter_label}: #{summary(rows.size)}", "", *lines ].join("\n")
    end

    private

    # "3 релізи з оцінкою 8–10", or "10 випадкових релізів із 37 …" when picked.
    def summary(count)
      return "#{SHOWN} випадкових #{ArtistScores::NOUNS.fetch(@kind).last} із #{count} з оцінкою 8–10" if count > SHOWN

      "#{Plural.count(count, *ArtistScores::NOUNS.fetch(@kind))} з оцінкою 8–10"
    end

    # " (альбоми)", or nothing for both kinds.
    def filter_label
      @kind ? " (#{ToListen::KIND_LABELS.fetch(@kind)})" : ""
    end

    def reviews
      reviews = Review.where(chat: @chat, user: @user, score: SCORES)
      reviews = reviews.where(release_id: Release.where(kind: @kind).select(:id)) if @kind
      reviews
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
