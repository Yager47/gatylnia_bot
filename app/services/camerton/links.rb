module Camerton
  # Finds the first supported music link in a Telegram message.
  module Links
    PLATFORMS = [ Platforms::YoutubeMusic, Platforms::AppleMusic, Platforms::Spotify ].index_by { |platform| platform::NAME }.freeze
    URL = %r{https?://[^\s<>"]+}

    def self.first_in(message)
      candidate_urls(message).lazy.filter_map { |url| parse(url) }.first
    end

    # The Link for one URL on any supported platform, or nil.
    def self.parse(url)
      PLATFORMS.each_value.lazy.filter_map { |platform| platform.parse(url) }.first
    end

    def self.platform(name)
      PLATFORMS.fetch(name)
    end

    # Plain URLs in the text or caption, then hyperlinked words (text_link
    # entities). Matching the text directly: entity offsets are in UTF-16
    # code units, not Ruby characters.
    def self.candidate_urls(message)
      text = message[:text] || message[:caption]
      entities = Array(message[:entities]) + Array(message[:caption_entities])

      text.to_s.scan(URL) + entities.filter_map { |entity| entity[:url] if entity[:type] == "text_link" }
    end
    private_class_method :candidate_urls
  end
end
