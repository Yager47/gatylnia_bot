require "net/http"

module Camerton
  # A song's or album's names read from its public open.spotify.com page,
  # the tags Spotify puts there for link previews. Spotify's API needs an
  # app with a Premium owner; the page needs nothing. Spotify's terms don't
  # allow scraping and the page can change at any time, so this is
  # best-effort: one request per shared link.
  class SpotifyPage
    # Worth retrying: rate limited (429), a server error, or a network failure.
    class TransientError < StandardError; end

    TIMEOUT = 5 # seconds
    # og:description starts with the artists: "Rick Astley · Album · 1987 ·
    # 10 songs" for an album, "The Kid LAROI, Justin Bieber · F*CK LOVE 3 ·
    # Song · 2021" for a track.
    SEPARATOR = " · ".freeze

    NETWORK_ERRORS = [ Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED, Errno::ECONNRESET ].freeze

    # Returns SourceMetadata, or nil when Spotify has no such release (400,
    # 404) or the page no longer has the names where expected.
    def fetch(url)
      html = page(url)
      names(html, url) if html
    end

    # The year it came out, or nil when the page doesn't say.
    def year(url)
      html = page(url)
      return unless html

      Nokogiri::HTML(html).at_css('meta[name="music:release_date"]')&.[]("content").to_s[/\A\d{4}/]&.to_i
    end

    private

    # Nil when there's no such page.
    def page(url)
      code, body = request(URI(url))

      case code
      when 200 then body
      when 429, 500.. then raise TransientError, "Spotify answered #{code}"
      end
    end

    # The name from the page's JSON-LD (og:title wraps an album's: "Listen to
    # X - Album by Y | Spotify"), the artists from og:description.
    def names(html, url)
      document = Nokogiri::HTML(html)
      title = document.css('script[type="application/ld+json"]').filter_map { |script| json_name(script.text) }.first
      author = document.at_css('meta[property="og:description"]')&.[]("content").to_s.split(SEPARATOR).first

      return SourceMetadata.new(title: title, author: author) if title.present? && author.present?

      Rails.logger.warn("Spotify page without names where expected: #{url}")
      nil
    end

    # A page's JSON-LD is one object or an array of them.
    def json_name(text)
      Array.wrap(JSON.parse(text)).grep(Hash).filter_map { |item| item["name"] }.first
    rescue JSON::ParserError
      nil
    end

    def request(uri)
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: TIMEOUT, read_timeout: TIMEOUT) do |http|
        http.request(Net::HTTP::Get.new(uri))
      end
      [ response.code.to_i, response.body ]
    rescue *NETWORK_ERRORS => e
      raise TransientError, "Spotify unreachable: #{e.class}"
    end
  end
end
