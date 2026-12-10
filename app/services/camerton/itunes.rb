require "net/http"

module Camerton
  # Apple's keyless iTunes Lookup API: a song's or album's names by its id,
  # in one store (country). Apple allows roughly 20 calls a minute.
  class Itunes
    # Worth retrying: rate limited (Apple answers 403 or 429), a server
    # error, or a network failure.
    class TransientError < StandardError; end

    LOOKUP = "https://itunes.apple.com/lookup".freeze
    TIMEOUT = 5 # seconds

    NETWORK_ERRORS = [ Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED, Errno::ECONNRESET ].freeze

    # Returns the first result, or nil when the store has no such id or
    # Apple rejects the request (400, 404).
    def lookup(id, country:)
      code, body = request(URI("#{LOOKUP}?#{URI.encode_www_form(id: id, country: country)}"))

      case code
      when 200 then JSON.parse(body)["results"]&.first
      when 403, 429, 500.. then raise TransientError, "iTunes answered #{code}"
      end
    end

    private

    def request(uri)
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: TIMEOUT, read_timeout: TIMEOUT) do |http|
        http.request(Net::HTTP::Get.new(uri))
      end
      [ response.code.to_i, response.body ]
    rescue *NETWORK_ERRORS => e
      raise TransientError, "iTunes unreachable: #{e.class}"
    end
  end
end
