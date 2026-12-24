module Camerton
  # Gives a release Discogs has no year for the one its platform shows: new
  # music is often shared before anyone adds it to Discogs, and some never
  # gets there. Extra info only, like DiscogsDetails: a failure is logged
  # and the release goes on without a year.
  class MissingYear
    def initialize(release, youtube: YoutubePage.new, spotify: SpotifyPage.new)
      @release = release
      @youtube = youtube
      @spotify = spotify
    end

    def call
      return unless @release.resolved? && @release.year.nil?

      year = lookup
      @release.update!(year: year) if year
    rescue YoutubePage::TransientError, YoutubeOembed::TransientError, SpotifyPage::TransientError, JSON::ParserError => e
      Rails.logger.warn("[Camerton::MissingYear] Release #{@release.id}: #{e.class}: #{e.message}")
    end

    private

    def lookup
      case @release.platform
      when Platforms::YoutubeMusic::NAME then @youtube.year(@release)
      when Platforms::Spotify::NAME then @spotify.year(@release.url)
      end
    end
  end
end
