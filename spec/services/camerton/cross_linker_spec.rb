require "rails_helper"

RSpec.describe Camerton::CrossLinker do
  let(:itunes) { instance_double(Camerton::Itunes, search: []) }
  let(:music_brainz) { instance_double(Camerton::MusicBrainz, release_groups: [], release_urls: []) }
  let(:album) { create(:release, :resolved, :album, artist: "Kendrick Lamar", title: "DAMN.") }

  def cross_link(release = album)
    described_class.new(release, itunes: itunes, music_brainz: music_brainz).call
  end

  def apple_album(name, id, artist: "Kendrick Lamar", store: "ua")
    { "artistName" => artist, "collectionName" => name, "collectionViewUrl" => "https://music.apple.com/#{store}/album/x/#{id}?uo=4" }
  end

  def links_of(release)
    Release.where(merged_into: release).order(:platform).pluck(:platform, :external_id)
  end

  describe "Apple Music" do
    it "adds the album with the same artist and title, mapped to the release" do
      allow(itunes).to receive(:search).with("Kendrick Lamar DAMN.", entity: "album", country: "ua")
        .and_return([ apple_album("DAMN. COLLECTORS EDITION.", "1440907513"), apple_album("DAMN.", "1440881722") ])

      cross_link

      found = Release.find_by!(platform: "apple_music", external_id: "1440881722")
      expect(found).to have_attributes(
        merged_into: album, kind: "album", status: "resolved", artist: "Kendrick Lamar", title: "DAMN.",
        url: "https://music.apple.com/ua/album/1440881722"
      )
      expect(album.reload.cross_links_checked_at).to be_present
    end

    it "matches names ignoring case, edition notes and Apple's single and EP marks" do
      hope = create(:release, :resolved, :album, artist: "Kalush Orchestra", title: "Hope")
      allow(itunes).to receive(:search).and_return([ apple_album("HOPE (Deluxe) - EP", "1600000001", artist: "kalush orchestra") ])

      cross_link(hope)

      expect(links_of(hope)).to eq([ [ "apple_music", "1600000001" ] ])
    end

    it "ignores results by another artist or with another title" do
      allow(itunes).to receive(:search).and_return([
        apple_album("DAMN.", "1", artist: "Kendrick Lamar Tribute Band"),
        apple_album("DAMN. (Live)", "2")
      ])

      cross_link

      expect(links_of(album)).to be_empty
      expect(album.reload.cross_links_checked_at).to be_present
    end

    it "searches the US store when the Ukrainian one has nothing" do
      allow(itunes).to receive(:search).with(anything, entity: "album", country: "ua").and_return([])
      allow(itunes).to receive(:search).with(anything, entity: "album", country: "us").and_return([ apple_album("DAMN.", "1223585496", store: "us") ])

      cross_link

      expect(Release.find_by!(external_id: "1223585496").url).to eq("https://music.apple.com/us/album/1223585496")
    end

    it "adds a song from its album page link" do
      song = create(:release, :resolved, artist: "Kendrick Lamar", title: "HUMBLE.")
      allow(itunes).to receive(:search).with("Kendrick Lamar HUMBLE.", entity: "song", country: "ua").and_return([
        { "artistName" => "Kendrick Lamar", "trackName" => "HUMBLE.", "trackViewUrl" => "https://music.apple.com/ua/album/humble/1440881722?i=1440882118&uo=4" }
      ])

      cross_link(song)

      expect(Release.find_by!(external_id: "1440882118")).to have_attributes(kind: "song", merged_into: song, url: "https://music.apple.com/ua/song/1440882118")
    end
  end

  describe "MusicBrainz" do
    before do
      allow(music_brainz).to receive(:release_groups).with(artist: "Kendrick Lamar", title: "DAMN.").and_return([
        { id: "chronic", title: "The DAMN Chronic Album", artist: "DJ Critical Hype, Kendrick Lamar & Dr. Dre" },
        { id: "b886", title: "DAMN.", artist: "Kendrick Lamar" }
      ])
    end

    it "adds the first Spotify and YouTube Music album links of the matching group" do
      allow(music_brainz).to receive(:release_urls).with("b886").and_return([
        "https://open.spotify.com/album/4eLPsYPBmXABThSJ821sqY",
        "https://itunes.apple.com/us/album/id1223585496",
        "https://music.youtube.com/playlist?list=OLAK5uy_damn",
        "https://open.spotify.com/album/0bLXUfNT34mna9aXq8ex68",
        "https://www.youtube.com/watch?v=tvTRZJ-4EyI"
      ])

      apple_album = create(:release, :resolved, :album, :apple_music, artist: "Kendrick Lamar", title: "DAMN.")

      cross_link(apple_album)

      expect(links_of(apple_album)).to eq([ [ "spotify", "4eLPsYPBmXABThSJ821sqY" ], [ "youtube_music", "OLAK5uy_damn" ] ])
    end

    it "takes Apple Music from MusicBrainz when Apple's search found nothing" do
      allow(music_brainz).to receive(:release_urls).with("b886").and_return([ "https://music.apple.com/us/album/1223585496" ])

      cross_link

      expect(links_of(album)).to eq([ [ "apple_music", "1223585496" ] ])
    end

    it "doesn't ask MusicBrainz about songs" do
      cross_link(create(:release, :resolved, artist: "Kendrick Lamar", title: "HUMBLE."))

      expect(music_brainz).not_to have_received(:release_groups)
    end

    it "doesn't ask when every platform is already linked" do
      allow(itunes).to receive(:search).and_return([ apple_album("DAMN.", "1440881722") ])
      create(:release, :resolved, :album, :spotify, artist: "Kendrick Lamar", title: "DAMN.", merged_into: album)

      cross_link

      expect(music_brainz).not_to have_received(:release_groups)
    end
  end

  it "searches only the platforms the release isn't on yet" do
    create(:release, :resolved, :album, :apple_music, artist: "Kendrick Lamar", title: "DAMN.", merged_into: album)

    cross_link

    expect(itunes).not_to have_received(:search)
    expect(music_brainz).to have_received(:release_groups)
  end

  it "keeps what it found and leaves the release unchecked when a service is down" do
    allow(itunes).to receive(:search).and_return([ apple_album("DAMN.", "1440881722") ])
    allow(music_brainz).to receive(:release_groups).and_raise(Camerton::MusicBrainz::TransientError, "MusicBrainz answered 503")

    cross_link

    expect(links_of(album)).to eq([ [ "apple_music", "1440881722" ] ])
    expect(album.reload.cross_links_checked_at).to be_nil
  end

  it "keeps going without Apple when Apple is down" do
    allow(itunes).to receive(:search).and_raise(Camerton::Itunes::TransientError, "iTunes answered 403")

    cross_link

    expect(music_brainz).to have_received(:release_groups)
    expect(album.reload.cross_links_checked_at).to be_nil
  end

  it "does nothing for a release already checked, not resolved, or without an artist" do
    [
      create(:release, :resolved, :album, cross_links_checked_at: 1.day.ago),
      create(:release, :album, status: :unresolvable),
      create(:release, :album, status: :resolved, artist: nil, title: "Untitled")
    ].each { |release| cross_link(release) }

    expect(itunes).not_to have_received(:search)
    expect(music_brainz).not_to have_received(:release_groups)
  end

  it "works on the release a merged one points to" do
    merged = create(:release, :resolved, :album, artist: "Kendrick Lamar", title: "DAMN.", merged_into: album)
    allow(itunes).to receive(:search).and_return([ apple_album("DAMN.", "1440881722") ])

    cross_link(merged)

    expect(links_of(album)).to include([ "apple_music", "1440881722" ])
  end

  context "when the found link was already shared as a release of its own" do
    it "merges the newer of the two into the older" do
      album # created first: the older one
      allow(itunes).to receive(:search).and_return([ apple_album("DAMN.", "1440881722") ])
      newer = create(:release, :resolved, :album, :apple_music, external_id: "1440881722", artist: "Kendrick Lamar", title: "DAMN (Remastered)")
      share = create(:release_share, release: newer)

      cross_link

      expect(newer.reload.merged_into).to eq(album)
      expect(share.reload.release).to eq(album)
    end

    it "moves this release and its links under the found one when that one is older" do
      older = create(:release, :resolved, :album, :apple_music, external_id: "1440881722", artist: "Kendrick Lamar", title: "DAMN (Remastered)")
      newer = create(:release, :resolved, :album, artist: "Kendrick Lamar", title: "DAMN.")
      spotify_link = create(:release, :resolved, :album, :spotify, merged_into: newer)
      allow(itunes).to receive(:search).and_return([ apple_album("DAMN.", "1440881722") ])

      cross_link(newer)

      expect(newer.reload.merged_into).to eq(older)
      expect(spotify_link.reload.merged_into).to eq(older)
      expect(older.reload.cross_links_checked_at).to be_present
    end

    it "does nothing when the link already belongs to this release" do
      create(:release, :resolved, :album, :apple_music, external_id: "1440881722", merged_into: album)

      expect { cross_link }.not_to change(Release, :count)
    end
  end
end
