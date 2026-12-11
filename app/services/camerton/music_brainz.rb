require "net/http"

module Camerton
  # MusicBrainz's free API: albums (release groups) by name, and the
  # streaming links its volunteers added to their editions. It asks for one
  # request a second and a User-Agent naming the client, and answers 503
  # when it's over its own load limit, which happens often.
  class MusicBrainz
    # Worth retrying later: still busy after RETRIES, a server error, or a
    # network failure.
    class TransientError < StandardError; end

    API = "https://musicbrainz.org/ws/2".freeze
    USER_AGENT = "gatylnia_bot/1.0 ( https://github.com/Yager47/gatylnia_bot )".freeze
    TIMEOUT = 5 # seconds
    PACE = 1.0 # seconds between requests
    RETRIES = 2 # after a 503 "busy", each a PACE later
    GROUPS = 5
    EDITIONS = 100

    NETWORK_ERRORS = [ Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED, Errno::ECONNRESET ].freeze

    # Jobs run as threads of one process (Solid Queue async mode), so the
    # pace is the process's, not one instance's.
    @pace_lock = Mutex.new
    @next_request_at = nil

    class << self
      # Waits until the next request is allowed: sleeps outside the lock,
      # so other threads only wait their own turn.
      def take_turn(clock:, sleeper:)
        wait = @pace_lock.synchronize do
          now = clock.call
          at = [ now, @next_request_at || now ].max
          @next_request_at = at + PACE
          at - now
        end
        sleeper.call(wait) if wait.positive?
      end

      def reset_pace
        @pace_lock.synchronize { @next_request_at = nil }
      end
    end

    def initialize(sleeper: ->(seconds) { sleep(seconds) }, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
      @sleeper = sleeper
      @clock = clock
    end

    # Albums matching the title and artist, best match first, each with its
    # artist credit joined as MusicBrainz shows it ("A, B & C").
    def release_groups(artist:, title:)
      query = %(releasegroup:"#{phrase(title)}" AND artist:"#{phrase(artist)}")
      data = get("release-group", query: query, limit: GROUPS)

      Array(data&.dig("release-groups")).map do |group|
        credit = Array(group["artist-credit"]).sum("") { |part| "#{part['name']}#{part['joinphrase']}" }
        { id: group["id"], title: group["title"], artist: credit }
      end
    end

    # The links of a group's official editions, the earliest edition's
    # first (undated ones last): the original release before reissues.
    def release_urls(group_id)
      data = get("release", "release-group" => group_id, inc: "url-rels", limit: EDITIONS)

      Array(data&.dig("releases"))
        .select { |release| release["status"] == "Official" }
        .sort_by { |release| release["date"].presence || "9999" }
        .flat_map { |release| Array(release["relations"]).filter_map { |relation| relation.dig("url", "resource") } }
    end

    private

    # A Lucene phrase: quotes and backslashes escaped.
    def phrase(text)
      text.to_s.gsub(/["\\]/) { |char| "\\#{char}" }
    end

    # The parsed answer, or nil when MusicBrainz has nothing (400, 404).
    def get(path, params)
      uri = URI("#{API}/#{path}?#{URI.encode_www_form(params.merge(fmt: 'json'))}")

      (RETRIES + 1).times do
        self.class.take_turn(clock: @clock, sleeper: @sleeper)
        code, body = request(uri)

        case code
        when 200 then return JSON.parse(body)
        when 503 then next
        when 429, 500.. then raise TransientError, "MusicBrainz answered #{code}"
        else return nil
        end
      end

      raise TransientError, "MusicBrainz answered 503 (busy)"
    end

    def request(uri)
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: TIMEOUT, read_timeout: TIMEOUT) do |http|
        http.request(Net::HTTP::Get.new(uri, "User-Agent" => USER_AGENT))
      end
      [ response.code.to_i, response.body ]
    rescue *NETWORK_ERRORS => e
      raise TransientError, "MusicBrainz unreachable: #{e.class}"
    end
  end
end
