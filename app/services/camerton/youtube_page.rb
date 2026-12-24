require "net/http"

module Camerton
  # The year a song or album came out, read from its public YouTube page:
  # the description YouTube writes for music its distributor sent
  # ("Provided to YouTube by … ℗ 2013 … Released on: 2013-04-05"). oEmbed
  # doesn't have it. The page can change at any time, so this is best-effort.
  class YoutubePage
    # Worth retrying: rate limited (429), a server error, or a network failure.
    class TransientError < StandardError; end

    HOST = "https://www.youtube.com".freeze
    TIMEOUT = 5 # seconds
    # The JSON string it's in, whatever the key: a server gets a page
    # without the player's "shortDescription".
    DESCRIPTION = /"Provided to YouTube by (?:[^"\\]|\\.)*"/
    RELEASED = /^Released on: (\d{4})-/
    # When the recording was first published. A reissue is "released" anew,
    # but often keeps the original ℗ year.
    PUBLISHED = /℗ (\d{4})\b/
    # Distributors also put typos and catalog numbers after the ℗.
    FIRST_YEAR = 1900

    NETWORK_ERRORS = [ Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED, Errno::ECONNRESET ].freeze

    def initialize(oembed: YoutubeOembed.new)
      @oembed = oembed
    end

    # Nil when YouTube doesn't say, as for a video someone uploaded. An
    # album's page has no date, so it's its first track's.
    def year(release)
      video_id = release.album? ? first_track(release) : release.external_id
      year_in(description(video_id)) if video_id
    end

    private

    def first_track(album)
      data = @oembed.fetch(album.url)
      Platforms::YoutubeMusic.first_track_id(data) if data
    end

    def description(video_id)
      literal = page(video_id)[DESCRIPTION]
      literal ? JSON.parse(literal) : ""
    end

    # The earlier of the two.
    def year_in(description)
      latest = Date.current.year + 1
      [ RELEASED, PUBLISHED ].filter_map { |pattern| description[pattern, 1]&.to_i }
        .select { |year| year.between?(FIRST_YEAR, latest) }.min
    end

    # "" when there's no such page.
    def page(video_id)
      code, body = request(URI("#{HOST}/watch?v=#{video_id}"))

      case code
      when 200 then body.dup.force_encoding(Encoding::UTF_8).scrub
      when 429, 500.. then raise TransientError, "YouTube answered #{code}"
      else ""
      end
    end

    def request(uri)
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: TIMEOUT, read_timeout: TIMEOUT) do |http|
        http.request(Net::HTTP::Get.new(uri, "Accept-Language" => "en"))
      end
      [ response.code.to_i, response.body ]
    rescue *NETWORK_ERRORS => e
      raise TransientError, "YouTube unreachable: #{e.class}"
    end
  end
end
