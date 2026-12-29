require "rails_helper"

RSpec.describe Camerton::GuessArchiveImport do
  let(:chat) { create(:chat, camerton_enabled: true) }
  let(:olya) { create(:user, username: "olya", chats: [ chat ]) }
  let(:petro) { create(:user, username: "petro", chats: [ chat ]) }

  def entry(video_id = "hiddenvid01", artist: "Unwound", title: "Corpse Pose", reviewer: petro)
    share_id = video_id.last(2).to_i * 10
    {
      "url" => "https://music.youtube.com/watch?v=#{video_id}", "artist" => artist, "title" => title,
      "shares" => [ { "id" => share_id, "user" => olya.telegram_id, "at" => "2024-05-01T12:00:00+03:00" } ],
      "reviews" => [ { "user" => reviewer.telegram_id, "score" => 9, "summary" => "каже, що гітари топ", "messages" => [
        { "id" => share_id + 1, "share" => share_id, "at" => "2024-05-01T13:00:00+03:00", "text" => "гітари топ" }
      ] } ]
    }
  end

  def import(*entries, dry_run: false)
    described_class.new(chat: chat, entries: entries, dry_run: dry_run).call
  end

  it "stores the release, share and review in a hidden chat, silently" do
    report = import(entry)

    archive = chat.guess_archives.sole
    expect(archive).to have_attributes(mode: "quiet", camerton_enabled: false, users: [])
    expect(Release.sole).to have_attributes(status: "resolved", artist: "Unwound", title: "Corpse Pose", external_id: "hiddenvid01")
    expect(archive.release_shares.sole).to have_attributes(user: olya, shared_at: Time.zone.parse("2024-05-01T12:00:00+03:00"))
    expect(archive.reviews.sole).to have_attributes(
      user: petro, score: 9, summary: "каже, що гітари топ", guessable: true, scored_at: Time.zone.parse("2024-05-01T13:00:00+03:00")
    )
    expect(ReviewMessage.sole).to have_attributes(text: "гітари топ", release_share: archive.release_shares.sole)
    expect(report).to have_attributes(releases: 1, reviews: 1, skipped: {})
    expect(fake_telegram.calls).to be_empty
    expect(ActiveJob::Base.queue_adapter.enqueued_jobs).to be_empty
  end

  it "adds nothing the second time" do
    import(entry)

    expect { expect(import(entry)).to have_attributes(releases: 0, reviews: 0, skipped: {}) }
      .not_to change { [ Chat, Release, ReleaseShare, Review, ReviewMessage ].map(&:count) }
  end

  it "writes nothing in a dry run" do
    olya && petro

    expect { expect(import(entry, dry_run: true)).to have_attributes(releases: 1, reviews: 1) }
      .not_to change { [ Chat, Release, ReleaseShare, Review, ReviewMessage ].map(&:count) }
  end

  it "skips releases the bot already has, by link or by name, and people who aren't in the chat" do
    create(:release, :resolved, external_id: "knownvideo1")
    create(:release, :resolved, artist: "Slint", title: "Washer")

    report = import(
      entry("knownvideo1", title: "By link"), entry("othervideo1", artist: "slint", title: "Washer (Remastered)"),
      entry("hiddenvid02", title: "Stranger", reviewer: create(:user))
    )

    expect(report).to have_attributes(releases: 0, reviews: 0, skipped: {
      already_in_the_bot: [ "Unwound — By link", "slint — Washer (Remastered)" ], unknown_users: [ "Unwound — Stranger" ]
    })
    expect(Review.count).to eq(0)
  end

  it "refuses to fill an archive's own archive" do
    archive = create(:chat, guess_archive_for: chat)

    expect { described_class.new(chat: archive, entries: []) }.to raise_error(ArgumentError)
  end
end
