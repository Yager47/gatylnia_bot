module Camerton
  module Platforms
    module AppleMusic
      NAME = "apple_music".freeze
      LABEL = "Apple Music".freeze
      HOST = "music.apple.com".freeze
      # The store the link was copied from ("ua", "us"): its catalog has the
      # release. Ids are the same in every store, so the store isn't part of
      # the release's identity, only of its URL.
      STORE = /\A[a-z]{2}\z/
      ID = /\A\d+\z/
      # Apple's own marks on an album's name, not part of it.
      KIND_MARK = /\s-\s(?:Single|EP)\z/

      # Returns a Link for an album (/album/…/{id}), a song picked in one
      # (?i={id}) or a song page (/song/…/{id}), or nil for anything else.
      def self.parse(url)
        uri = URI.parse(url)
        return unless uri.host&.downcase == HOST

        store, type, *, id = uri.path.to_s.split("/").drop(1)
        store = store.to_s.downcase
        return unless STORE.match?(store) && ID.match?(id.to_s)

        params = URI.decode_www_form(uri.query.to_s).to_h
        case type
        when "album" then params.key?("i") ? link(store, :song, params["i"]) : link(store, :album, id)
        when "song" then link(store, :song, id)
        end
      rescue URI::InvalidURIError, ArgumentError
        nil
      end

      # Names from the store the link came from, or nil when Apple has none.
      def self.source_metadata(release, itunes: Itunes.new)
        store = URI.parse(release.url).path.split("/")[1]
        result = itunes.lookup(release.external_id, country: store)
        return unless result

        title = release.album? ? result["collectionName"] : result["trackName"]
        SourceMetadata.new(title: title, author: result["artistName"])
      end

      # Apple's names are already clean, so no AI cleaner: only its " - EP"
      # and " - Single" marks go.
      def self.names(source)
        ReleaseNameCleaner::Result.new(artist: source.author, title: without_kind_mark(source.title))
      end

      def self.without_kind_mark(title)
        title.to_s.sub(KIND_MARK, "")
      end

      def self.link(store, kind, id)
        return unless ID.match?(id.to_s)

        path = kind == :album ? "album" : "song"
        Link.new(platform: NAME, kind: kind, external_id: id, url: "https://#{HOST}/#{store}/#{path}/#{id}")
      end
      private_class_method :link
    end
  end
end
