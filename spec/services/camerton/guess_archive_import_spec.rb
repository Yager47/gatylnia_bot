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

  describe "the rest of the chat" do
    let!(:known) do
      create(:release, :resolved, artist: "Known", title: "Song").tap do |release|
        share = create(:release_share, chat: chat, release: release, user: olya)
        [ olya, petro ].each { |user| create(:review_message, release_share: share, review: create(:review, chat: chat, release: release, user: user, score: 7, scored_at: Time.current)) }
      end
    end

    # Every list and stat that takes no reply; text only, as a page's
    # buttons carry new ids each time.
    def replies
      [
        "топ", "дно", "топ пісні", "топ за місяць", "критики", "артисти", "суперечливі", "статистика", "камертони", "мій смак", "жанри",
        "ачівки", "мої ачівки", "смак з @olya", "що послухати", "що переслухати", "оцінки unwound", "оцінки known"
      ].to_h do |command|
        reply = Camerton::StatsCommand.new(command: command, chat: chat, user: petro).call
        [ command, reply.respond_to?(:text) ? reply.text : reply ]
      end
    end

    it "answers every command as if nothing was imported" do
      before = replies
      expect(before.values).to all(be_present)

      import(entry)

      expect(replies).to eq(before)
    end

    it "gets no messages, achievements or points from the recurring jobs" do
      import(entry)
      archive = chat.guess_archives.sole

      perform_enqueued_jobs { [ CamertonRemindersJob, CheckAllAchievementsJob, PointsSummariesJob ].each(&:perform_now) }
      CheckAchievementsJob.perform_now(archive)

      expect(archive.messages.count + archive.achievements.count + archive.points.count).to eq(0)
      expect(fake_telegram.sent_messages.pluck(:chat_id)).not_to include(archive.telegram_id)
      expect(fake_telegram.sent_messages.pluck(:text).join).not_to include("Unwound", "Corpse Pose")
    end

    it "sees a re-shared release as new, without the archive's review" do
      import(entry)
      share = create(:release_share, chat: chat, release: Release.find_by!(external_id: "hiddenvid01"), user: olya)

      announcement = Camerton::ShareAnnouncement.new(share).text

      expect(announcement).to include("Corpse Pose")
      expect(announcement).not_to include("вже скидали")
      expect(replies["що послухати"]).to include("Corpse Pose")
      expect(replies["оцінки unwound"]).not_to include("9")
    end
  end
end
