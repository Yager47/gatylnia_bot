module Camerton
  # The numbers behind a chat's year recap ("підсумки року"), as plain JSON
  # to store in YearRecap: totals, YearRecapTrivia's lighter numbers, the
  # year's top and bottom songs and albums, the awards, a card per member and
  # what the chat laughed at (YearRecapLaughs). Ids only, no names: the
  # messages name releases and members when they're sent.
  #
  # Three things are prepared ahead and kept in the chat's YearRecap, so a run
  # takes them from there and puts them back: "discussions" (the year's
  # biggest, written by the AI once, as that costs too much to repeat),
  # "earlier" (laughs from before the bot recorded the chat) and
  # "name_calling" (who called whom підор, YearRecapWord's: counted by hand up
  # to its "until", and every run adds the messages since).
  #
  # The year is the Kyiv calendar year up to `now` (the recap goes out on
  # Dec 31). A score counts when its review's first message was sent in it
  # (Achievements::Reviews), so scores from a ratings file, which have no
  # messages and no real date, never count. Shares count from history
  # imports too, except in the top and bottom: those are live shares only
  # (announced by the bot), as the chat saw them. Releases that came from a
  # ratings file (#from_files) are left out of every top and bottom.
  #
  # A fixed number of queries however much the chat has done: the year's
  # reviews and shares are loaded once (hundreds of rows) and the members'
  # cards are worked out from them.
  class YearRecapBuilder
    LIMIT = Ranking::LIMIT
    MIN_SCORES = Ranking::MIN_SCORES
    # A favourite artist or style needs this many of the member's reviews.
    MIN_FAVOURITE = 2
    TOP_STYLES = 3
    # A smaller score change isn't much of a change of mind.
    MIN_CHANGE = 2
    # The bottom only has mid and bad releases (Review::LABELS): with few
    # albums scored, the worst ten would otherwise reach well-liked ones.
    BOTTOM_UNDER = Review::LABELS[:good].min
    PREPARED = %w[discussions earlier name_calling].freeze
    # Not "підорвати" or "підорожник".
    NAME = { "під[ао]р" => /під[ао]р(?!в|ож)/i }.freeze
    NAMES = /під[ао]р(?:и|і|ів|ам|ами|ах|аси|асів|асам|асами|кі|ками)(?![[:alpha:]])/i

    def initialize(chat:, year:, now: Time.current)
      @chat = chat
      @year = year
      @now = now
      start = Time.zone.local(year)
      @range = start..[ start.end_of_year, now ].min
      @period = Achievements::Period.new(:year, @range)
    end

    def call
      {
        "year" => @year,
        "built_at" => @now.iso8601,
        "totals" => totals,
        **YearRecapTrivia.new(year: @year, shares: shares, releases: releases, reviews: reviews, from_files: from_files).to_h,
        **rankings("song", "songs"),
        **rankings("album", "albums"),
        "awards" => awards,
        "members" => members,
        **YearRecapLaughs.new(chat: @chat, range: @range, earlier: prepared["earlier"]).to_h,
        **prepared,
        "name_calling" => YearRecapWord.new(saved: prepared["name_calling"], chats: [ @chat ], range: @range, stems: NAME, plural: NAMES).to_h
      }
    end

    private

    def prepared
      @prepared ||= YearRecap.find_by(chat: @chat, year: @year)&.data.to_h.slice(*PREPARED)
    end

    # Ids of releases a member's ratings file (RatingsImport) had before the
    # chat shared them, if it ever did: that member's score isn't dated, so
    # an average here would leave it out.
    def from_files
      @from_files ||= @chat.reviews.spreadsheet.distinct.pluck(:release_id).to_set
    end

    # The year's scored reviews with their release and first_at (the first
    # message's time).
    def reviews
      @reviews ||= Achievements::Reviews.first_sent_in(@chat, @range)
        .select("reviews.*", "firsts.first_at AS first_at")
        .includes(:release)
        .to_a
    end

    # [[release_id, user_id, shared_at], ...] of the year's shares.
    def shares
      @shares ||= @chat.release_shares.where(shared_at: @range).pluck(:release_id, :user_id, :shared_at)
    end

    # The shared ones, by id.
    def releases
      @releases ||= Release.where(id: shares.map(&:first).uniq).index_by(&:id)
    end

    def totals
      kinds = releases.values.map(&:kind).tally
      {
        "shares" => shares.size,
        "releases" => kinds.values.sum,
        "albums" => kinds.fetch("album", 0),
        "songs" => kinds.fetch("song", 0),
        "scores" => reviews.size,
        "people" => reviews.map(&:user_id).uniq.size,
        "average" => average(reviews),
        "busiest_month" => busiest_month
      }
    end

    # The Kyiv month with the most shares, the later one on a tie.
    def busiest_month
      month, count = shares.map { |_release_id, _user_id, shared_at| shared_at.in_time_zone.month }
        .tally.max_by { |month, count| [ count, month ] }
      { "month" => month, "shares" => count } if month
    end

    # { "top_songs" => [...], "bottom_songs" => [...] } for one kind. The
    # bottom never repeats a release from the top and stays under
    # BOTTOM_UNDER.
    def rankings(kind, plural)
      top = ranking(kind, best: true)
      bottom = ranking(kind, best: false, except: top.pluck("release_id"), under: BOTTOM_UNDER)
      { "top_#{plural}" => top, "bottom_#{plural}" => bottom }
    end

    # [{ release_id, average, scores }, ...] of live shares of the kind with
    # at least MIN_SCORES of the year's scores, best (or worst) first, each
    # averaging under `under` if given; ties go to the release with more
    # scores.
    def ranking(kind, best:, except: [], under: nil)
      live = @chat.release_shares.where(shared_at: @range).where.not(announced_at: nil).select(:release_id)
      direction = best ? "DESC" : "ASC"

      Achievements::Reviews.first_sent_in(@chat, @range)
        .where(release_id: live).where(release_id: Release.where(kind: kind).select(:id))
        .where.not(release_id: except + from_files.to_a)
        .group(:release_id)
        .having("COUNT(*) >= ?", MIN_SCORES)
        .then { |scope| under ? scope.having("AVG(reviews.score) < ?", under) : scope }
        .order(Arel.sql("AVG(reviews.score) #{direction}, COUNT(*) DESC, reviews.release_id"))
        .limit(LIMIT)
        .pluck(:release_id, Arel.sql("AVG(reviews.score)"), Arel.sql("COUNT(*)"))
        .map { |release_id, value, count| { "release_id" => release_id, "average" => value.to_f.round(2), "scores" => count } }
    end

    # The year's titles, each with everyone tied for the best value. One
    # with nobody in the running is left out.
    def awards
      {
        "sharer" => rule("best_sharer").standings(@chat, @period).transform_values(&:to_f),
        "critic" => reviews.map(&:user_id).tally,
        "grumbler" => rule("grumbler").standings(@chat, @period),
        "turncoat" => rule("turncoat").levels(@chat, @period),
        "archaeologist" => rule("archaeologist").levels(@chat, @period)
      }.filter_map do |code, values|
        next if values.empty?

        best = values.values.max
        { "code" => code, "user_ids" => values.select { |_user_id, value| value == best }.keys.sort, "value" => best }
      end
    end

    def rule(code)
      Achievements::RULES.find { |candidate| candidate.code == code }
    end

    # A card per member who scored something this year, most scores first.
    def members
      achievements = @chat.achievements.active.where(awarded_at: @range).pluck(:user_id, :code)
      holders = achievements.uniq.map(&:last).tally
      changes = ReviewScoreChange.joins(:review).where(reviews: { chat_id: @chat.id }, changed_at: @range)
        .pluck("reviews.user_id", "reviews.release_id", :from_score, :to_score, :changed_at)

      reviews.group_by(&:user_id).sort_by { |user_id, own| [ -own.size, user_id ] }.map do |user_id, own|
        own = own.sort_by { |review| [ review.first_at, review.id ] }
        {
          "user_id" => user_id,
          "scores" => own.size,
          "average" => average(own),
          "score_counts" => score_counts(own),
          "favourite" => favourite(own),
          "hated" => hated(own),
          "top_artist" => top_artist(own),
          "top_styles" => top_styles(own),
          "longest_streak" => longest_streak(own),
          "achievements" => achievements_of(user_id, achievements, holders),
          "change_of_mind" => change_of_mind(changes.select { |row| row.first == user_id }),
          "best_share" => best_share(user_id)
        }
      end
    end

    # How many of each score, 1 to 10: [count of 1s, ..., count of 10s].
    def score_counts(own)
      tally = own.map(&:score).tally
      (1..10).map { |score| tally.fetch(score, 0) }
    end

    # The best-scored review, the earliest on a tie. `own` is in date order,
    # and max_by/min_by keep the first of equals.
    def favourite(own)
      review_card(own.max_by(&:score))
    end

    # The worst-scored one, unless every review got the same score.
    def hated(own)
      worst = own.min_by(&:score)
      review_card(worst) if worst.score < own.max_by(&:score).score
    end

    def review_card(review)
      { "release_id" => review.release_id, "score" => review.score, "summary" => review.summary }
    end

    # The artist the member scored most (by name, in any case), the better
    # average on a tie; named as the member first wrote it.
    def top_artist(own)
      groups = own.select { |review| review.release.artist.present? }.group_by { |review| review.release.artist.downcase }
        .values.select { |group| group.size >= MIN_FAVOURITE }
      group = groups.max_by { |candidate| [ candidate.size, average(candidate) ] }
      { "name" => group.first.release.artist, "scores" => group.size, "average" => average(group) } if group
    end

    # Up to TOP_STYLES Discogs styles of the most scored releases, in the
    # alphabet's order on a tie.
    def top_styles(own)
      own.flat_map { |review| Array(review.release.styles) }.tally
        .select { |_name, count| count >= MIN_FAVOURITE }
        .min_by(TOP_STYLES) { |name, count| [ -count, name ] }
        .map { |name, count| { "name" => name, "scores" => count } }
    end

    # The longest run of Kyiv days with a review, from Серія's minimum; the
    # earliest of equal runs.
    def longest_streak(own)
      days = own.map { |review| review.first_at.in_time_zone.to_date }.uniq.sort
      runs = days.slice_when { |day, following| following != day + 1 }.to_a
      run = runs.max_by(&:size)
      return if run.nil? || run.size < Achievements::Rules::Streak::MIN_DAYS

      { "days" => run.size, "from" => run.first.iso8601, "to" => run.last.iso8601 }
    end

    # How many achievements the member got this year (Перевзувач or a
    # weekly title counts once per week it was won), and the one the fewest
    # members of the chat got this year.
    def achievements_of(user_id, achievements, holders)
      codes = achievements.select { |holder, _code| holder == user_id }.map(&:last)
      return if codes.empty?

      order = Achievements::RULES.map(&:code)
      rarest = codes.uniq.min_by { |code| [ holders.fetch(code), order.index(code) || order.size ] }
      { "count" => codes.size, "rarest_code" => rarest }
    end

    # The member's biggest single score change of at least MIN_CHANGE, the
    # latest on a tie.
    def change_of_mind(rows)
      _user_id, release_id, from, to = rows.select { |_user_id, _release_id, from, to, _at| (to - from).abs >= MIN_CHANGE }
        .max_by { |_user_id, _release_id, from, to, at| [ (to - from).abs, at ] }
      { "release_id" => release_id, "from" => from, "to" => to } if release_id
    end

    # Of the releases the member shared this year, the one the others
    # scored best (their own score left out), the one with more scores on a
    # tie.
    def best_share(user_id)
      shared = shares.filter_map { |release_id, sharer, _at| release_id if sharer == user_id }.to_set
      scored = reviews.select { |review| shared.include?(review.release_id) && review.user_id != user_id }
      release_id, others = scored.group_by(&:release_id)
        .max_by { |id, group| [ average(group), group.size, -id ] }
      { "release_id" => release_id, "average" => average(others), "scores" => others.size } if release_id
    end

    # Nil without reviews.
    def average(reviews)
      return if reviews.empty?

      (reviews.sum(&:score).to_f / reviews.size).round(2)
    end
  end
end
