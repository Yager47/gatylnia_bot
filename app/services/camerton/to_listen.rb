require "erb"

module Camerton
  # "@bot що послухати [альбоми|пісні] [жанр або артист] [@нік]": the 10
  # latest releases a member hasn't scored yet, however old, optionally only
  # albums or songs and only those whose Discogs genre or style
  # (Release.with_genre) or artist (Release.with_artist) contains the text:
  # "jazz" also finds Jazzanova, "coltrane" any genre by Coltrane. A release is
  # either shared in the chat, by its latest share, or only in another
  # member's ratings import (RatingsImport), by when it was last scored.
  # Releases the member skipped (ReleaseSkipper) are left out too. On their
  # own list, the member also sees how many skips they have left this month.
  # Like the daily digest, the member's own releases (ReleaseOwners: the ones
  # they brought to the chat first, not re-shares) are left out and a reply
  # that wasn't a review doesn't count. Each release links to its latest
  # share (or YouTube Music when that has no link, or it was never shared),
  # as in the digest, so the text is Telegram HTML. Ten to a page, newest
  # first (the Ще button, ListPages); a page past the last clamps to it, as
  # the list can shrink between presses. Seven queries however many releases
  # the chat has (one for pseudonyms; one fewer with no imports), plus one
  # when the text finds nothing and one for the skips left.
  class ToListen
    SHOWN = 10
    KIND_LABELS = { "album" => "альбоми", "song" => "пісні" }.freeze
    # "Не знайшов … з жанром": genitive plural.
    KIND_NOT_FOUND = { "album" => "альбомів", "song" => "пісень" }.freeze

    # kind: "album" or "song"; query: any text, matched as a substring of the
    # genres, styles and artist.
    # show_skips: add how many skips the member has left (their own list).
    # page: 0 for the first ten.
    def initialize(chat:, user:, kind: nil, query: nil, show_skips: false, page: 0)
      @chat = chat
      @user = user
      @kind = kind
      @query = query
      @show_skips = show_skips
      @requested_page = page
    end

    # Telegram HTML.
    def text
      name = ERB::Util.html_escape(@chat.member_names.name(@user))
      return nothing_left(name) if total.zero?

      # Each source's newest (page + 1) * 10 hold the page's ten, whatever the mix.
      shown = (page + 1) * SHOWN
      shares = latest_shares.includes(:release).order(shared_at: :desc, id: :desc).limit(shown).to_a
      entries = shares.map { |share| [ share.shared_at, Formatting.release_link(share, @chat) ] } + latest_imported(shown)

      # Newest first; sort_by isn't stable, so the index keeps each list's order on a tie.
      lines = entries.each_with_index.sort_by { |(at, _), index| [ -at.to_f, index ] }
        .drop(page * SHOWN).first(SHOWN).map { |(_, line), _| line }

      [ "🎧 Що ще послухати — #{name}#{filter_label}:", "", *lines, *Formatting.page_footer(page, pages, total), *skips_left ].join("\n")
    end

    def pages
      [ (total + SHOWN - 1) / SHOWN, 1 ].max
    end

    # The page shown: the one asked for, at most the last.
    def page
      @requested_page.clamp(0, pages - 1)
    end

    private

    # Releases left to listen to.
    def total
      @total ||= pending.distinct.count(:release_id) + imported.distinct.count(:release_id)
    end

    def skips_left
      return [] unless @show_skips

      [ "", "⏭ Пропусків лишилось цього місяця: #{ReleaseSkipper.left(chat: @chat, user: @user)}/#{ReleaseSkip::MONTHLY_LIMIT}" ]
    end

    # Text nobody shared or imported reads better as that than as "all scored".
    def nothing_left(name)
      if @query && !in_chat?(matching_releases)
        "🎧 Не знайшов у чаті #{KIND_NOT_FOUND.fetch(@kind, 'релізів')} з жанром чи артистом «#{ERB::Util.html_escape(@query)}»."
      else
        "🎧 #{name}#{filter_label}: усе вже оцінено."
      end
    end

    # " (альбоми, rock)", or nothing without filters.
    def filter_label
      parts = [ KIND_LABELS[@kind], @query && ERB::Util.html_escape(@query) ].compact
      parts.any? ? " (#{parts.join(', ')})" : ""
    end

    def matching_releases
      Release.matching(kind: @kind, query: @query)
    end

    def in_chat?(releases)
      ids = releases.select(:id)
      @chat.release_shares.exists?(release_id: ids) || Review.where(chat: @chat, release_id: ids).exists?
    end

    def scored
      Review.where(chat: @chat, user: @user).where.not(score: nil).select(:release_id)
    end

    # The chat's shares of releases the member neither owns (ReleaseOwners:
    # brought to the chat first), scored nor skipped, within the filters.
    # Imported releases need no skip check: only a shared one can be skipped.
    def pending
      own = ReleaseOwners.release_ids(@chat, @user)
      skipped = ReleaseSkip.where(chat: @chat, user: @user).select(:release_id)

      shares = @chat.release_shares.where.not(release_id: own).where.not(release_id: scored).where.not(release_id: skipped)
      shares = shares.where(release_id: matching_releases.select(:id)) if @kind || @query
      shares
    end

    # Other members' scores of releases never shared in the chat (their
    # ratings imports) that the member hasn't scored, within the filters.
    # The member's own imports are scored, so they're left out too.
    def imported
      reviews = Review.where(chat: @chat).where.not(user: @user).where.not(score: nil)
        .where.not(release_id: @chat.release_shares.select(:release_id)).where.not(release_id: scored)
      reviews = reviews.where(release_id: matching_releases.select(:id)) if @kind || @query
      reviews
    end

    # [[last scored at, link], ...] for the `limit` latest imported releases.
    def latest_imported(limit)
      scored_at = imported.group(:release_id).order(Arel.sql("MAX(reviews.scored_at) DESC NULLS LAST"), :release_id).limit(limit).maximum(:scored_at)
      releases = Release.where(id: scored_at.keys).index_by(&:id)

      scored_at.map { |release_id, at| [ at, Formatting.platform_link(releases.fetch(release_id)) ] }
    end

    # The latest share of each pending release: a re-share brings it back up.
    def latest_shares
      newest_per_release = pending.select("DISTINCT ON (release_shares.release_id) release_shares.*")
        .order(:release_id, shared_at: :desc, id: :desc)

      ReleaseShare.from(newest_per_release, :release_shares)
    end
  end
end
