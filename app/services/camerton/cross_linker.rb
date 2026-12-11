module Camerton
  # Finds a resolved release on the platforms it wasn't shared from and
  # keeps each link found as a Release merged into it, so sharing that link
  # later lands on this release at once. Apple Music comes from iTunes
  # Search; Spotify and YouTube Music only from MusicBrainz, and only for
  # albums (its songs carry plain YouTube videos, not streaming links).
  # A result counts only with the same artist and title as the release
  # (ReleaseMerge's rules), so a cover, a live album or a deluxe reissue
  # with extra tracks isn't taken for it. Nothing found, nothing kept.
  #
  # Runs once per release (cross_links_checked_at). A service that is down
  # is skipped and the release stays unchecked for a later run; this never
  # raises for it, so the announcement isn't held up.
  class CrossLinker
    PLATFORMS = Links::PLATFORMS.keys.freeze
    # The group's own store first, then the biggest catalog.
    STORES = %w[ua us].freeze

    def initialize(release, itunes: Itunes.new, music_brainz: MusicBrainz.new)
      @release = release.canonical
      @itunes = itunes
      @music_brainz = music_brainz
    end

    def call
      return unless linkable?

      complete = true
      found = []

      if missing(found).include?(Platforms::AppleMusic::NAME)
        complete &= attempt { found << apple_link }
      end
      if @release.album? && missing(found).any?
        complete &= attempt { found.concat(music_brainz_links(missing(found))) }
      end

      found.compact.each { |link| keep(link) }
      @release.update!(cross_links_checked_at: Time.current) if complete
    end

    private

    def linkable?
      @release.resolved? && @release.cross_links_checked_at.nil? && @release.artist.present? && @release.title.present?
    end

    # Platforms with no link yet: not the release's own, not one merged into
    # it, not one found in this run.
    def missing(found)
      present = Release.where(merged_into_id: @release.id).distinct.pluck(:platform)
      PLATFORMS - [ @release.platform, *present, *found.compact.map(&:platform) ]
    end

    # Runs a lookup; false when its service is down.
    def attempt
      yield
      true
    rescue Itunes::TransientError, MusicBrainz::TransientError => e
      Rails.logger.warn("Cross-linking release #{@release.id} skipped a service: #{e.message}")
      false
    end

    def apple_link
      entity = @release.album? ? "album" : "song"
      term = "#{@release.artist} #{@release.title}"

      STORES.each do |store|
        match = @itunes.search(term, entity: entity, country: store).find do |result|
          title = @release.album? ? Platforms::AppleMusic.without_kind_mark(result["collectionName"]) : result["trackName"]
          same_name?(result["artistName"], title)
        end
        return Platforms::AppleMusic.parse(match[@release.album? ? "collectionViewUrl" : "trackViewUrl"]) if match
      end

      nil
    end

    # The first link per missing platform among the matching group's
    # editions, earliest edition first.
    def music_brainz_links(platforms)
      group = @music_brainz.release_groups(artist: @release.artist, title: @release.title)
        .find { |candidate| same_name?(candidate[:artist], candidate[:title]) }
      return [] unless group

      @music_brainz.release_urls(group[:id])
        .filter_map { |url| Links.parse(url) }
        .select { |link| link.kind == :album && platforms.include?(link.platform) }
        .uniq(&:platform)
    end

    def same_name?(artist, title)
      artist.to_s.strip.downcase == @release.artist.strip.downcase &&
        ReleaseMerge.base_title(title.to_s) == ReleaseMerge.base_title(@release.title)
    end

    # A new link becomes a Release merged into this one. A link already
    # shared as a release of its own is the same release: the newer of the
    # two merges into the older, which is the release from then on.
    def keep(link)
      existing = Release.find_by(platform: link.platform, external_id: link.external_id)
      return create_link(link) unless existing

      other = existing.canonical
      return if other == @release

      older, newer = [ @release, other ].sort_by(&:id)
      ReleaseMerge.new(newer, into: older).call
      @release = older.reload
    end

    def create_link(link)
      Release.create_or_find_by!(platform: link.platform, external_id: link.external_id) do |release|
        release.assign_attributes(
          kind: link.kind, url: link.url, status: :resolved,
          artist: @release.artist, title: @release.title, merged_into: @release
        )
      end
    end
  end
end
