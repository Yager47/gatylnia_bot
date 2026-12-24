require "rails_helper"

RSpec.describe AnnounceReleaseJob do
  let(:share) { create(:release_share, release: create(:release)) }

  # The reply's names, without the links line (ShareAnnouncement's specs).
  def announced_names
    fake_telegram.sent_messages.sole[:text].lines.first.chomp
  end

  before do
    allow_any_instance_of(Camerton::Discogs).to receive(:search_masters).and_return([])
    allow_any_instance_of(Camerton::CrossLinker).to receive(:call)
    allow_any_instance_of(Camerton::YoutubePage).to receive(:year).and_return(nil)
  end

  it "announces new music Discogs doesn't have with the year from its page" do
    share.release.update!(status: :resolved, artist: "Queen", title: "Bohemian Rhapsody")
    allow_any_instance_of(Camerton::YoutubePage).to receive(:year).and_return(2026)

    described_class.perform_now(share)

    expect(share.release.reload.year).to eq(2026)
    expect(fake_telegram.sent_messages.sole[:text]).to include("2026")
  end

  it "looks the release up, then announces it" do
    allow(Camerton::Platforms::YoutubeMusic).to receive(:source_metadata)
      .and_return(Camerton::SourceMetadata.new(title: "Never Gonna Give You Up", author: "Rick Astley - Topic"))
    allow_any_instance_of(Camerton::ReleaseNameCleaner).to receive(:call)
      .and_return(Camerton::ReleaseNameCleaner::Result.new(artist: "Rick Astley", title: "Never Gonna Give You Up"))

    described_class.perform_now(share)

    expect(share.release.reload).to be_resolved
    expect(announced_names).to eq("🎵 Rick Astley — Never Gonna Give You Up · пісня")
    expect(CheckAchievementsJob).to have_been_enqueued.with(share.chat)
  end

  it "replies first, then adds the links found on the other platforms to the reply" do
    share.release.update!(status: :resolved, artist: "Queen", title: "Bohemian Rhapsody")
    sent_before_linking = nil
    allow_any_instance_of(Camerton::CrossLinker).to receive(:call) do
      sent_before_linking = fake_telegram.sent_messages.size
      create(:release, :resolved, :apple_music, merged_into: share.release)
    end

    described_class.perform_now(share)

    expect(sent_before_linking).to eq(1)
    expect(fake_telegram.edited_messages.sole[:text]).to include(">Apple Music</a>")
  end

  it "announces a duplicate link as the release it was merged into, with its history" do
    earlier = create(:release, :resolved, artist: "Rick Astley", title: "Never Gonna Give You Up")
    create(:release_share, chat: share.chat, release: earlier, shared_at: Time.zone.local(2026, 3, 12))
    allow(Camerton::Platforms::YoutubeMusic).to receive(:source_metadata)
      .and_return(Camerton::SourceMetadata.new(title: "Never Gonna Give You Up (Lyrics)", author: "Lyrics Channel"))
    allow_any_instance_of(Camerton::ReleaseNameCleaner).to receive(:call)
      .and_return(Camerton::ReleaseNameCleaner::Result.new(artist: "Rick Astley", title: "Never Gonna Give You Up"))

    described_class.perform_now(share)

    expect(share.reload.release).to eq(earlier)
    expect(fake_telegram.sent_messages.sole[:text]).to include("вже скидали 12.03")
  end

  it "adds Discogs' album, year and styles to the announcement" do
    share.release.update!(status: :resolved, artist: "Queen", title: "Bohemian Rhapsody")
    allow_any_instance_of(Camerton::Discogs).to receive_messages(
      search_masters: [ { "id" => 7, "year" => "1975", "format" => [ "Vinyl", "LP", "Album" ] } ],
      master: { "id" => 7, "title" => "A Night At The Opera", "year" => 1975, "genres" => [ "Rock" ], "styles" => [ "Hard Rock", "Art Rock", "Prog Rock" ] }
    )

    described_class.perform_now(share)

    expect(announced_names).to eq("🎵 Queen — Bohemian Rhapsody · пісня · A Night At The Opera, 1975 · Hard Rock, Art Rock")
  end

  it "announces without Discogs details when Discogs fails" do
    share.release.update!(status: :resolved, artist: "Queen", title: "Bohemian Rhapsody")
    allow_any_instance_of(Camerton::Discogs).to receive(:search_masters).and_raise(Camerton::Discogs::TransientError, "Discogs answered 503")

    described_class.perform_now(share)

    expect(announced_names).to eq("🎵 Queen — Bohemian Rhapsody · пісня")
    expect(described_class).not_to have_been_enqueued
  end

  it "retries without announcing when YouTube is temporarily unavailable" do
    allow(Camerton::Platforms::YoutubeMusic).to receive(:source_metadata)
      .and_raise(Camerton::YoutubeOembed::TransientError, "YouTube oEmbed answered 503")

    described_class.perform_now(share)

    expect(share.release.reload).to be_pending
    expect(fake_telegram.sent_messages).to be_empty
    expect(described_class).to have_been_enqueued.with(share)
  end

  it "retries without announcing when Spotify is temporarily unavailable" do
    share.update!(release: create(:release, :spotify))
    allow(Camerton::Platforms::Spotify).to receive(:source_metadata)
      .and_raise(Camerton::SpotifyPage::TransientError, "Spotify answered 503")

    described_class.perform_now(share)

    expect(share.release.reload).to be_pending
    expect(fake_telegram.sent_messages).to be_empty
    expect(described_class).to have_been_enqueued.with(share)
  end

  it "retries without announcing when Apple is temporarily unavailable" do
    share.update!(release: create(:release, :apple_music))
    allow(Camerton::Platforms::AppleMusic).to receive(:source_metadata)
      .and_raise(Camerton::Itunes::TransientError, "iTunes answered 503")

    described_class.perform_now(share)

    expect(share.release.reload).to be_pending
    expect(fake_telegram.sent_messages).to be_empty
    expect(described_class).to have_been_enqueued.with(share)
  end

  it "retries when Telegram is unreachable, keeping the looked-up names" do
    share.release.update!(status: :resolved, artist: "Queen", title: "Bohemian Rhapsody")
    allow(fake_telegram).to receive(:send_message).and_raise(Faraday::ConnectionFailed, "Telegram unreachable")

    described_class.perform_now(share)

    expect(share.reload.announced_at).to be_nil
    expect(described_class).to have_been_enqueued.with(share)
  end
end
