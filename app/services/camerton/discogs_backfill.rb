module Camerton
  # Asks Discogs about releases that never were: the history import resolved
  # them without DiscogsDetails. With recheck_unmatched, also about those
  # checked before with no match (after a better search). Paced to the rate
  # limit (DiscogsLookup makes four requests a release at most); a failed
  # release stays as it was for the next run, so it's safe to stop and run
  # again.
  class DiscogsBackfill
    REQUESTS_PER_RELEASE = 4
    # Discogs counts requests over a moving minute: after a 429 or another
    # failure, a full minute lets the window clear.
    FAILURE_PAUSE = 60 # seconds

    Report = Data.define(:matched, :unmatched, :failed)

    # A release never checked has no master either.
    def self.releases(recheck_unmatched: false)
      releases = Release.resolved.where(merged_into_id: nil).where.not(artist: [ nil, "" ])
      recheck_unmatched ? releases.where(discogs_master_id: nil) : releases.where(discogs_checked_at: nil)
    end

    def initialize(discogs: Discogs.new, recheck_unmatched: false, sleeper: ->(seconds) { sleep(seconds) }, output: $stdout)
      @discogs = discogs
      @recheck_unmatched = recheck_unmatched
      @sleeper = sleeper
      @output = output
    end

    def pause
      60.0 / @discogs.requests_per_minute * REQUESTS_PER_RELEASE
    end

    def call
      counts = Hash.new(0)

      self.class.releases(recheck_unmatched: @recheck_unmatched).find_each do |release|
        checked_at = release.discogs_checked_at
        DiscogsDetails.new(release, discogs: @discogs, recheck_unmatched: @recheck_unmatched).call
        outcome = outcome(release, checked_at)
        counts[outcome] += 1
        @output.puts "#{release.id} #{Formatting.release(release)}: #{describe(release, outcome)}"
        @sleeper.call(outcome == :failed ? FAILURE_PAUSE : pause)
      end

      Report.new(matched: counts[:matched], unmatched: counts[:unmatched], failed: counts[:failed])
    end

    private

    # A failure leaves discogs_checked_at as it was: nil, or a recheck's old time.
    def outcome(release, checked_at)
      if release.discogs_checked_at == checked_at then :failed
      elsif release.discogs_master_id then :matched
      else :unmatched
      end
    end

    def describe(release, outcome)
      case outcome
      when :failed then "failed, left for the next run"
      when :unmatched then "no match"
      else [ *release.genres, *release.styles ].join(", ").presence || "matched, no genres"
      end
    end
  end
end
