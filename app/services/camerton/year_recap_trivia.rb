module Camerton
  # The year recap's lighter numbers: when each member shares music, music
  # of which year they share, the best and worst of what came out that very
  # year, and a few curiosities.
  # Plain JSON, worked out from what YearRecapBuilder has already loaded, so
  # it runs no queries.
  #
  # Unlike the main top and bottom, history imports count everywhere here;
  # releases from a ratings file are left out of the best and worst too.
  # A release's year, artist and styles come from Discogs, so one it didn't
  # match is left out of what needs them.
  class YearRecapTrivia
    # A member with fewer shares than this has no habits to speak of.
    MIN_SHARES = 3
    # As for a member's favourites: once isn't a trend.
    MIN_RELEASES = 2
    NEW_RELEASES = 5

    # shares: [[release_id, user_id, shared_at], ...]; releases: by id;
    # reviews: the year's scored ones, release preloaded; from_files: a Set of
    # release ids (YearRecapBuilder#from_files).
    def initialize(year:, shares:, releases:, reviews:, from_files: Set.new)
      @year = year
      @shares = shares.sort_by { |release_id, _user_id, shared_at| [ shared_at, release_id ] }
      @releases = releases
      @reviews = reviews
      @from_files = from_files
    end

    def to_h
      {
        "hours" => hours,
        "years" => years,
        "top_new" => new_releases.select { |row| row["average"] >= YearRecapBuilder::BOTTOM_UNDER }.first(NEW_RELEASES),
        "bottom_new" => new_releases.select { |row| row["average"] < YearRecapBuilder::BOTTOM_UNDER }.reverse.first(NEW_RELEASES),
        "trivia" => {
          "decade" => decade, "artist_of_the_chat" => artist, "style" => style,
          "weekday" => weekday, "record_day" => record_day, "divisive" => divisive
        }.compact
      }
    end

    private

    # The Kyiv hour each member shared the most in, the earlier one on a
    # tie; whoever shares the most first.
    def hours
      @shares.group_by { |_release_id, user_id, _at| user_id }.select { |_user_id, own| own.size >= MIN_SHARES }.map do |user_id, own|
        hour, count = most(own.map { |_release_id, _user_id, at| at.in_time_zone.hour })
        { "user_id" => user_id, "hour" => hour, "shares" => count, "total" => own.size }
      end.sort_by { |row| [ -row["total"], row["user_id"] ] }
    end

    # The release year each member shared the most releases of, the earlier
    # one on a tie; whoever shares the most first. The recap year is left
    # out, here and in the decade: new music would win nearly every time.
    def years
      by_member = @shares.group_by { |_release_id, user_id, _at| user_id }.sort_by { |user_id, own| [ -own.size, user_id ] }
      by_member.filter_map do |user_id, own|
        year, count = most(own.map(&:first).uniq.filter_map { |id| @releases.fetch(id).year } - [ @year ])
        { "user_id" => user_id, "year" => year, "releases" => count } if count.to_i >= MIN_RELEASES
      end
    end

    # Songs and albums that came out this year with enough scores, best
    # first.
    def new_releases
      @new_releases ||= @reviews.select { |review| review.release.year == @year }.group_by(&:release_id)
        .select { |id, own| own.size >= YearRecapBuilder::MIN_SCORES && @from_files.exclude?(id) }
        .map { |id, own| { "release_id" => id, "average" => (own.sum(&:score).to_f / own.size).round(2), "scores" => own.size } }
        .sort_by { |row| [ -row["average"], -row["scores"], row["release_id"] ] }
    end

    def decade
      decade, count = most((shared.filter_map(&:year) - [ @year ]).map { |year| year / 10 * 10 })
      { "decade" => decade, "releases" => count } if decade
    end

    def artist
      names = shared.filter_map(&:artist)
      key, count = most(names.map(&:downcase))
      { "name" => names.find { |name| name.downcase == key }, "releases" => count } if count.to_i >= MIN_RELEASES
    end

    def style
      name, count = most(shared.flat_map { |release| Array(release.styles) })
      { "name" => name, "releases" => count } if count.to_i >= MIN_RELEASES
    end

    # From 1 (Monday) to 7.
    def weekday
      day, count = most(@shares.map { |_release_id, _user_id, at| at.in_time_zone.to_date.cwday })
      { "weekday" => day, "shares" => count } if day
    end

    # The most one member shared in a day, the earlier day on a tie.
    def record_day
      (day, user_id), count = most(@shares.map { |_release_id, user_id, at| [ at.in_time_zone.to_date, user_id ] })
      { "user_id" => user_id, "date" => day.iso8601, "shares" => count } if count.to_i >= MIN_RELEASES
    end

    # The release with the widest gap between two members' scores, if it's
    # at least from bad to good; the one more people scored on a tie.
    def divisive
      id, own = @reviews.group_by(&:release_id).max_by { |id, own| [ spread(own), own.size, -id ] }
      return if id.nil? || spread(own) < Review::LABELS[:good].min - Review::LABELS[:bad].max

      { "release_id" => id, "low" => own.map(&:score).min, "high" => own.map(&:score).max }
    end

    def spread(own)
      own.map(&:score).max - own.map(&:score).min
    end

    def shared
      @shared ||= @shares.map(&:first).uniq.map { |id| @releases.fetch(id) }
    end

    # [value, how many times]; the smaller value on a tie, nil for none.
    def most(values)
      values.tally.min_by { |value, count| [ -count, value ] }
    end
  end
end
