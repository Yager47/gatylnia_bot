module Camerton
  module Platforms
    module Spotify
      NAME = "spotify".freeze
      LABEL = "Spotify".freeze
      HOST = "open.spotify.com".freeze
      # /track/{id} or /album/{id}, after an optional language prefix
      # (/intl-uk/). Ids are 22 base-62 characters.
      PATH = %r{\A(?:/intl-[a-z]{2}(?:-[a-z]{2})?)?/(?<type>track|album)/(?<id>[A-Za-z0-9]{22})/?\z}i
      KINDS = { "track" => :song, "album" => :album }.freeze

      # Returns a Link for a track or album URL, or nil for anything else.
      # Short spotify.link URLs aren't read: their id is only known after a
      # redirect, a network call this can't make.
      def self.parse(url)
        uri = URI.parse(url)
        return unless uri.host&.downcase == HOST

        match = PATH.match(uri.path.to_s)
        return unless match

        type = match[:type].downcase
        Link.new(platform: NAME, kind: KINDS.fetch(type), external_id: match[:id], url: "https://#{HOST}/#{type}/#{match[:id]}")
      rescue URI::InvalidURIError, ArgumentError
        nil
      end

      # Names from the release's page, or nil when it has none.
      def self.source_metadata(release, page: SpotifyPage.new)
        page.fetch(release.url)
      end

      # Spotify's names are already clean: no AI cleaner.
      def self.names(source)
        ReleaseNameCleaner::Result.new(artist: source.author, title: source.title)
      end
    end
  end
end
