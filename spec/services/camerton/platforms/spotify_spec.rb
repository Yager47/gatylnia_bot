require "rails_helper"

RSpec.describe Camerton::Platforms::Spotify do
  describe ".parse" do
    it "reads a track link without its tracking parameters" do
      link = described_class.parse("https://open.spotify.com/track/4cOdK2wGLETKBW3PvgPWqT?si=a1b2c3d4e5f6")

      expect(link).to eq(Camerton::Link.new(
        platform: "spotify", kind: :song, external_id: "4cOdK2wGLETKBW3PvgPWqT",
        url: "https://open.spotify.com/track/4cOdK2wGLETKBW3PvgPWqT"
      ))
    end

    it "reads an album link" do
      link = described_class.parse("https://open.spotify.com/album/6N9PS4QXF1D0OWPk0Sxtb4")

      expect(link).to have_attributes(kind: :album, external_id: "6N9PS4QXF1D0OWPk0Sxtb4", url: "https://open.spotify.com/album/6N9PS4QXF1D0OWPk0Sxtb4")
    end

    it "reads a link with a language prefix" do
      expect(described_class.parse("https://open.spotify.com/intl-uk/track/4cOdK2wGLETKBW3PvgPWqT"))
        .to have_attributes(kind: :song, external_id: "4cOdK2wGLETKBW3PvgPWqT", url: "https://open.spotify.com/track/4cOdK2wGLETKBW3PvgPWqT")
    end

    it "ignores links that aren't a track or an album" do
      [
        "https://open.spotify.com/artist/0gxyHStUsqpMadRV0Di1Qt",
        "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M",
        "https://open.spotify.com/episode/4rOoJ6Egrf8K2IrywzwOMk",
        "https://open.spotify.com/track/tooshort",
        "https://open.spotify.com/track/4cOdK2wGLETKBW3PvgPWq!",
        "https://spotify.link/AbCdEf123", # a short link: the id is only known after a redirect
        "https://music.apple.com/us/album/x/1559885420"
      ].each do |url|
        expect(described_class.parse(url)).to be_nil, url
      end
    end
  end

  describe ".source_metadata" do
    it "reads the release's page" do
      release = build(:release, :spotify)
      page = instance_double(Camerton::SpotifyPage)
      source = Camerton::SourceMetadata.new(title: "Never Gonna Give You Up", author: "Rick Astley")
      allow(page).to receive(:fetch).with(release.url).and_return(source)

      expect(described_class.source_metadata(release, page: page)).to eq(source)
    end
  end

  describe ".names" do
    it "uses Spotify's names as they are" do
      source = Camerton::SourceMetadata.new(title: "STAY (with Justin Bieber)", author: "The Kid LAROI, Justin Bieber")

      expect(described_class.names(source))
        .to eq(Camerton::ReleaseNameCleaner::Result.new(artist: "The Kid LAROI, Justin Bieber", title: "STAY (with Justin Bieber)"))
    end
  end
end
