require "rails_helper"

RSpec.describe Camerton::SpotifyPage do
  subject(:page) { described_class.new }

  # The parts of a real open.spotify.com page the bot reads.
  def spotify_html(name:, description:)
    <<~HTML
      <html><head>
      <meta property="og:title" content="Listen to #{name} - Album by Someone | Spotify"/>
      <meta property="og:description" content="#{description}"/>
      <script type="application/ld+json">#{{ "@type" => "MusicAlbum", "name" => name, "description" => "Listen to #{name} on Spotify." }.to_json}</script>
      </head><body></body></html>
    HTML
  end

  def spotify_answers(code, body = "")
    allow(page).to receive(:request).and_return([ code, body ])
  end

  describe "#fetch" do
    it "reads a track's name and artists" do
      spotify_answers(200, spotify_html(name: "STAY (with Justin Bieber)", description: "The Kid LAROI, Justin Bieber · F*CK LOVE 3: OVER YOU · Song · 2021"))

      expect(page.fetch("https://open.spotify.com/track/5PjdY0CKGZdEuoNab3yDmX"))
        .to eq(Camerton::SourceMetadata.new(title: "STAY (with Justin Bieber)", author: "The Kid LAROI, Justin Bieber"))
      expect(page).to have_received(:request).with(URI("https://open.spotify.com/track/5PjdY0CKGZdEuoNab3yDmX"))
    end

    it "reads an album's name and artist" do
      spotify_answers(200, spotify_html(name: "Whenever You Need Somebody", description: "Rick Astley · Album · 1987 · 10 songs"))

      expect(page.fetch("https://open.spotify.com/album/6N9PS4QXF1D0OWPk0Sxtb4"))
        .to eq(Camerton::SourceMetadata.new(title: "Whenever You Need Somebody", author: "Rick Astley"))
    end

    # Some pages wrap their JSON-LD in an array.
    it "reads the name from a JSON-LD array" do
      spotify_answers(200, <<~HTML)
        <meta property="og:description" content="Rick Astley · Whenever You Need Somebody · Song · 1987"/>
        <script type="application/ld+json">#{[ { "@type" => [ "CreativeWork", "MusicRecording" ], "name" => "Never Gonna Give You Up" } ].to_json}</script>
      HTML

      expect(page.fetch("https://open.spotify.com/track/4cOdK2wGLETKBW3PvgPWqT"))
        .to eq(Camerton::SourceMetadata.new(title: "Never Gonna Give You Up", author: "Rick Astley"))
    end

    it "returns nil when Spotify has no such release" do
      [ 400, 404 ].each do |code|
        spotify_answers(code)

        expect(page.fetch("https://open.spotify.com/album/0000000000000000000000")).to be_nil, code.to_s
      end
    end

    it "returns nil and warns when the page no longer has the names where expected" do
      spotify_answers(200, "<html><head><title>Spotify</title></head></html>")
      allow(Rails.logger).to receive(:warn)

      expect(page.fetch("https://open.spotify.com/track/5PjdY0CKGZdEuoNab3yDmX")).to be_nil
      expect(Rails.logger).to have_received(:warn).with(/Spotify page.*5PjdY0CKGZdEuoNab3yDmX/)
    end

    it "raises a transient error on rate limiting and server errors" do
      [ 429, 500, 503 ].each do |code|
        spotify_answers(code)

        expect { page.fetch("https://open.spotify.com/track/5PjdY0CKGZdEuoNab3yDmX") }
          .to raise_error(described_class::TransientError, /#{code}/)
      end
    end

    it "turns network failures into transient errors" do
      allow(page).to receive(:request).and_call_original
      allow(Net::HTTP).to receive(:start).and_raise(Net::OpenTimeout)

      expect { page.fetch("https://open.spotify.com/track/5PjdY0CKGZdEuoNab3yDmX") }
        .to raise_error(described_class::TransientError, /OpenTimeout/)
    end
  end

  it "reads the release year, if the page has one" do
    page = described_class.new
    allow(page).to receive(:request).and_return([ 200, '<meta name="music:release_date" content="2026-12-17"/>' ], [ 200, "<html></html>" ], [ 404, "" ])

    expect(Array.new(3) { page.year("https://open.spotify.com/album/1") }).to eq([ 2026, nil, nil ])
  end
end
