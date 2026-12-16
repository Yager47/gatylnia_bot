module Camerton
  # Finds a release's original year and genres on Discogs, and for a song the
  # studio album it first came out on. Two requests: a search for masters
  # (Discogs groups every pressing and reissue of a record under one master),
  # then the chosen master for its year, genres and styles. Up to two more
  # searches when the name as it is finds nothing (search_variants).
  class DiscogsLookup
    Result = Data.define(:master_id, :year, :album_title, :genres, :styles)

    # Version labels that aren't part of the name on Discogs:
    # "Uptown Top Ranking (Remastered 2001)", "Jezebel [Live]".
    TRAILING_LABELS = /(\s*[(\[][^)\]]*[)\]])+\z/
    # A genre that says nothing about the music (sermons, interviews).
    IGNORED_GENRES = [ "Non-Music" ].freeze
    # Discogs search often finds nothing for a word with punctuation in it
    # ("Lonnie's Lament", "Ersatz G.B.", "Pledge!"), but finds it with the
    # apostrophes and dots dropped ("Ersatz GB") and other punctuation turned
    # into spaces. Only as a fallback: some names are found only as they are
    # ("L.A. Woman"), and others as a different master ("Help!" vs "Help").
    # "&" stays: it's part of names like "Sly & Robbie".
    JOINING_PUNCTUATION = /['’.]/
    SPLITTING_PUNCTUATION = /[^\p{L}\p{N}\s&]/
    # Discogs often files a leader's band under the leader: "Joe Henderson
    # Quintet" finds nothing, "Joe Henderson" finds Inner Urge.
    ENSEMBLE = /\A(?:The\s+)?(.+?)\s+(?:Trio|Quartet|Quintet|Sextet|Septet|Octet)\z/i

    def initialize(release, discogs: Discogs.new)
      @release = release
      @discogs = discogs
    end

    # Nil when Discogs has no matching master.
    def call
      candidate = search_variants.lazy.filter_map { |params| pick(@discogs.search_masters(**params)) }.first
      return unless candidate

      master = @discogs.master(candidate["id"])
      return unless master

      Result.new(
        master_id: master["id"],
        year: master["year"].to_i.nonzero?,
        album_title: album_title(candidate, master),
        genres: Array(master["genres"]) - IGNORED_GENRES,
        styles: Array(master["styles"])
      )
    end

    private

    # The names to search, each only when the ones before found nothing: as
    # they are, without punctuation, then a band under its leader.
    def search_variants
      artist = @release.artist
      leader = artist[ENSEMBLE, 1]
      [
        search_params(artist, bare_title),
        search_params(searchable(artist), searchable(bare_title)),
        (search_params(searchable(leader), searchable(bare_title)) if leader)
      ].compact.uniq
    end

    def search_params(artist, title)
      { artist: artist }.merge(@release.album? ? { release_title: title } : { track: title })
    end

    # Text with nothing but punctuation stays as it is.
    def searchable(text)
      text.gsub(JOINING_PUNCTUATION, "").gsub(SPLITTING_PUNCTUATION, " ").squish.presence || text
    end

    def bare_title
      @bare_title ||= @release.title.sub(TRAILING_LABELS, "").presence || @release.title
    end

    # The earliest master, skipping compilations, and bootlegs unless there's
    # nothing official. For a song, albums go before singles and EPs. Discogs'
    # top hit for a well-known song is often a later single, not the album
    # ("Bohemian Rhapsody" => a 1992 cassette single).
    def pick(results)
      results = results.reject { |result| format?(result, "Compilation") }
      results = prefer(results) { |result| !format?(result, "Unofficial Release") }
      results = prefer(results) { |result| format?(result, "Album") } if @release.song?

      results.select { |result| result["year"].to_i.positive? }.min_by { |result| result["year"].to_i } || results.first
    end

    def prefer(results, &)
      results.select(&).presence || results
    end

    def format?(result, name)
      Array(result["format"]).include?(name)
    end

    # Only for a song on an album, and not when the album is named after it.
    def album_title(candidate, master)
      return unless @release.song? && format?(candidate, "Album")

      master["title"] unless master["title"].to_s.casecmp?(bare_title)
    end
  end
end
