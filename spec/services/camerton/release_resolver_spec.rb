require "rails_helper"

RSpec.describe Camerton::ReleaseResolver do
  let(:cleaner) { instance_double(Camerton::ReleaseNameCleaner) }
  let(:release) { create(:release) }
  let(:source) { Camerton::SourceMetadata.new(title: "Queen – Bohemian Rhapsody (Official Video)", author: "Queen Official") }

  def resolve
    described_class.new(release, cleaner: cleaner).call
  end

  it "stores the cleaned names and the raw ones" do
    allow(Camerton::Platforms::YoutubeMusic).to receive(:source_metadata).with(release).and_return(source)
    allow(cleaner).to receive(:call).with(kind: "song", source: source)
      .and_return(Camerton::ReleaseNameCleaner::Result.new(artist: "Queen", title: "Bohemian Rhapsody"))

    resolve

    expect(release.reload).to have_attributes(
      status: "resolved", artist: "Queen", title: "Bohemian Rhapsody",
      source_title: source.title, source_author: "Queen Official"
    )
  end

  it "merges the release into an earlier one with the same name" do
    earlier = create(:release, :resolved)
    share = create(:release_share, release: release)
    allow(Camerton::Platforms::YoutubeMusic).to receive(:source_metadata).and_return(source)
    allow(cleaner).to receive(:call).and_return(Camerton::ReleaseNameCleaner::Result.new(artist: "Queen", title: "Bohemian Rhapsody"))

    resolve

    expect(release.reload.merged_into).to eq(earlier)
    expect(share.reload.release).to eq(earlier)
  end

  it "merges a shared remaster into the album it remasters" do
    album = create(:release, :album)
    original = create(:release, :resolved, :album, artist: "The Beatles", title: "Revolver")
    share = create(:release_share, release: album)
    allow(Camerton::Platforms::YoutubeMusic).to receive(:source_metadata).and_return(source)
    allow(cleaner).to receive(:call).and_return(Camerton::ReleaseNameCleaner::Result.new(artist: "The Beatles", title: "Revolver (Remastered 2009)"))

    described_class.new(album, cleaner: cleaner).call

    expect(album.reload).to have_attributes(title: "Revolver", merged_into: original)
    expect(share.reload.release).to eq(original)
  end

  it "drops edition notes from the title" do
    allow(Camerton::Platforms::YoutubeMusic).to receive(:source_metadata).and_return(source)
    allow(cleaner).to receive(:call).and_return(Camerton::ReleaseNameCleaner::Result.new(artist: "Miles Davis", title: "What It Is (2022 Remaster)"))

    resolve

    expect(release.reload).to have_attributes(title: "What It Is", source_title: source.title)
  end

  it "falls back to the raw title and no artist when the model returns blanks" do
    allow(Camerton::Platforms::YoutubeMusic).to receive(:source_metadata).and_return(source)
    allow(cleaner).to receive(:call).and_return(Camerton::ReleaseNameCleaner::Result.new(artist: "", title: ""))

    resolve

    expect(release.reload).to have_attributes(status: "resolved", artist: nil, title: source.title)
  end

  it "takes Spotify's names without asking the model" do
    release = create(:release, :spotify)
    allow(Camerton::Platforms::Spotify).to receive(:source_metadata).with(release)
      .and_return(Camerton::SourceMetadata.new(title: "Never Gonna Give You Up", author: "Rick Astley"))
    allow(cleaner).to receive(:call)

    described_class.new(release, cleaner: cleaner).call

    expect(release.reload).to have_attributes(status: "resolved", artist: "Rick Astley", title: "Never Gonna Give You Up")
    expect(cleaner).not_to have_received(:call)
  end

  context "with an Apple Music release" do
    let(:release) { create(:release, :album, :apple_music) }

    before do
      allow(Camerton::Platforms::AppleMusic).to receive(:source_metadata).with(release)
        .and_return(Camerton::SourceMetadata.new(title: "Hope - EP", author: "Kalush Orchestra"))
      allow(cleaner).to receive(:call)
    end

    it "takes Apple's names without asking the model" do
      resolve

      expect(release.reload).to have_attributes(
        status: "resolved", artist: "Kalush Orchestra", title: "Hope",
        source_title: "Hope - EP", source_author: "Kalush Orchestra"
      )
      expect(cleaner).not_to have_received(:call)
    end

    it "merges it into the same album shared from YouTube Music" do
      earlier = create(:release, :resolved, :album, artist: "Kalush Orchestra", title: "Hope")

      resolve

      expect(release.reload.merged_into).to eq(earlier)
    end
  end

  it "marks the release unresolvable without asking the model when the platform has nothing" do
    allow(Camerton::Platforms::YoutubeMusic).to receive(:source_metadata).and_return(nil)
    allow(cleaner).to receive(:call)

    resolve

    expect(release.reload).to be_unresolvable
    expect(cleaner).not_to have_received(:call)
  end

  it "does nothing for a release that isn't pending" do
    release.update!(status: :resolved, artist: "Queen", title: "Bohemian Rhapsody")
    allow(Camerton::Platforms::YoutubeMusic).to receive(:source_metadata)

    resolve

    expect(Camerton::Platforms::YoutubeMusic).not_to have_received(:source_metadata)
  end
end
