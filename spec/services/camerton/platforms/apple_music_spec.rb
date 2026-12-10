require "rails_helper"

RSpec.describe Camerton::Platforms::AppleMusic do
  describe ".parse" do
    it "reads an album link, without its slug and tracking parameters" do
      link = described_class.parse("https://music.apple.com/ua/album/whenever-you-need-somebody/1559885420?uo=4&l=uk")

      expect(link).to eq(Camerton::Link.new(
        platform: "apple_music", kind: :album, external_id: "1559885420",
        url: "https://music.apple.com/ua/album/1559885420"
      ))
    end

    it "reads a song picked inside an album link" do
      link = described_class.parse("https://music.apple.com/us/album/never-gonna-give-you-up/1559885420?i=1559885421")

      expect(link).to eq(Camerton::Link.new(
        platform: "apple_music", kind: :song, external_id: "1559885421",
        url: "https://music.apple.com/us/song/1559885421"
      ))
    end

    it "reads a song link" do
      link = described_class.parse("https://music.apple.com/us/song/never-gonna-give-you-up/1559885421")

      expect(link).to have_attributes(kind: :song, external_id: "1559885421", url: "https://music.apple.com/us/song/1559885421")
    end

    it "reads links without a slug and with an upper-case store" do
      expect(described_class.parse("https://music.apple.com/US/album/1559885420"))
        .to have_attributes(kind: :album, external_id: "1559885420", url: "https://music.apple.com/us/album/1559885420")
    end

    it "is the same release whichever store the link is from" do
      ua = described_class.parse("https://music.apple.com/ua/album/x/1559885420")
      us = described_class.parse("https://music.apple.com/us/album/x/1559885420")

      expect([ ua.platform, ua.external_id ]).to eq([ us.platform, us.external_id ])
    end

    it "ignores links that aren't a song or an album" do
      [
        "https://music.apple.com/us/artist/rick-astley/669771",
        "https://music.apple.com/us/playlist/todays-hits/pl.f4d106fed2bd41149aaacabb233eb5eb",
        "https://music.apple.com/us/album/never-gonna-give-you-up/notanid",
        "https://music.apple.com/us/album/x/1559885420?i=notanid",
        "https://music.apple.com/album/x/1559885420", # no store
        "https://itunes.apple.com/us/album/x/id1559885420",
        "https://music.youtube.com/watch?v=lYBUbBu4W08"
      ].each do |url|
        expect(described_class.parse(url)).to be_nil, url
      end
    end
  end

  describe ".source_metadata" do
    let(:itunes) { instance_double(Camerton::Itunes) }

    it "takes a song's name and artist from its store" do
      release = build(:release, :apple_music)
      allow(itunes).to receive(:lookup).with(release.external_id, country: "ua")
        .and_return("wrapperType" => "track", "trackName" => "Never Gonna Give You Up", "artistName" => "Rick Astley")

      expect(described_class.source_metadata(release, itunes: itunes))
        .to eq(Camerton::SourceMetadata.new(title: "Never Gonna Give You Up", author: "Rick Astley"))
    end

    it "takes an album's name and artist" do
      release = build(:release, :album, :apple_music)
      allow(itunes).to receive(:lookup).with(release.external_id, country: "ua")
        .and_return("wrapperType" => "collection", "collectionName" => "Whenever You Need Somebody", "artistName" => "Rick Astley")

      expect(described_class.source_metadata(release, itunes: itunes))
        .to eq(Camerton::SourceMetadata.new(title: "Whenever You Need Somebody", author: "Rick Astley"))
    end

    it "returns nil when Apple doesn't know the release" do
      release = build(:release, :apple_music)
      allow(itunes).to receive(:lookup).and_return(nil)

      expect(described_class.source_metadata(release, itunes: itunes)).to be_nil
    end
  end

  describe ".names" do
    def names(title, author: "Kalush Orchestra")
      described_class.names(Camerton::SourceMetadata.new(title: title, author: author))
    end

    it "uses Apple's names as they are" do
      expect(names("Stefania")).to eq(Camerton::ReleaseNameCleaner::Result.new(artist: "Kalush Orchestra", title: "Stefania"))
    end

    it "drops Apple's single and EP marks" do
      expect(names("Stefania - Single").title).to eq("Stefania")
      expect(names("Hope - EP").title).to eq("Hope")
    end

    it "keeps a dash that is part of the name" do
      expect(names("Live - At the Royal Albert Hall").title).to eq("Live - At the Royal Albert Hall")
    end
  end
end
