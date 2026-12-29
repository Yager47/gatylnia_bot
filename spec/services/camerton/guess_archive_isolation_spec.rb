require "rails_helper"

# A guess archive (GuessArchiveImport) feeds only "вгадай реліз" of its own
# chat. Everything else a chat can show, send, award or pay is compared
# before and after an import. The last example moves the same rows into the
# chat, so each comparison is known to notice a leak.
RSpec.describe "Guess archive isolation" do
  # A Monday and the 1st, under the 2027 жмихкоїни rules: the weekly, monthly
  # and week-old-release achievements are all decided this morning.
  let(:monday) { Time.zone.local(2027, 2, 1, 9) }
  let(:chat) { create(:chat, camerton_enabled: true) }
  let(:other_chat) { create(:chat, camerton_enabled: true) }
  let(:users) { %w[olya petro ivan].map { |name| create(:user, username: name, first_name: name, chats: [ chat, other_chat ]) } }
  let(:shared_at) { Time.zone.local(2027, 1, 25, 12) }

  before do
    travel_to(monday)
    [ chat, other_chat ].each do |known_chat|
      release = create(:release, :resolved, artist: "Known", title: "Song #{known_chat.id}", genres: [ "Jazz" ])
      share = create(:release_share, chat: known_chat, release: release, user: users.first, shared_at: shared_at, announced_at: shared_at)
      users.zip([ 7, 6, 8 ]) do |user, score|
        review = create(:review, chat: known_chat, release: release, user: user, score: score, scored_at: shared_at + 1.hour)
        create(:review_message, review: review, release_share: share, sent_at: shared_at + 1.hour)
      end
    end
  end

  # Four songs and an album by one artist, all scored by all three members,
  # as recent as the chat's own, plus a song nobody but its sharer scored.
  def entries
    urls = Array.new(5) { |index| "https://music.youtube.com/watch?v=hiddenvid0#{index}" } << "https://music.youtube.com/playlist?list=OLAK5uy_hidden"
    urls.each_with_index.map do |url, index|
      id = (index + 1) * 100
      reviewers = index == 4 ? users.first(1) : users
      {
        "url" => url, "artist" => "Unwound", "title" => "Hidden #{index}",
        "shares" => [ { "id" => id, "user" => users.first.telegram_id, "at" => shared_at.iso8601 } ],
        "reviews" => reviewers.zip([ 10, 10, 1 ]).each_with_index.map do |(user, score), number|
          { "user" => user.telegram_id, "score" => score, "summary" => "каже, що космос", "messages" => [
            { "id" => id + number + 1, "share" => id, "at" => (shared_at + 1.day).iso8601, "text" => "гітари мов з підвалу" }
          ] }
        end
      }
    end
  end

  def import
    Camerton::GuessArchiveImport.new(chat: chat, entries: entries, dry_run: false).call
    Release.where(artist: "Unwound").update_all(genres: [ "Rock" ])
    chat.guess_archives.sole
  end

  COMMANDS = [
    "топ", "дно", "топ пісні", "топ альбоми", "топ за місяць", "дно за тиждень", "критики", "артисти", "суперечливі", "статистика",
    "камертони", "мій смак", "смак з @olya", "жанри", "ачівки", "мої ачівки", "що послухати", "що послухати rock", "що переслухати",
    "оцінки unwound", "мої оцінки unwound"
  ].freeze

  # Everything a chat shows, by name: the commands two days after the shares,
  # with that week's achievements awarded, then the recap and Monday's jobs.
  # Rolled back, so it can be taken twice.
  def snapshot(of)
    result = {}
    ActiveRecord::Base.transaction(requires_new: true) do
      fresh = Chat.find(of.id)
      travel_to(shared_at + 2.days)
      CheckAchievementsJob.perform_now(fresh)
      # Sorted lines: що переслухати shuffles.
      COMMANDS.each { |command| result[command] = lines(Camerton::StatsCommand.new(command: command, chat: fresh, user: users.second).call) }
      travel_to(monday)
      result["year recap"] = Camerton::YearRecapBuilder.new(chat: fresh, year: 2027).call.to_json
      result.merge!(after_jobs(of))
      raise ActiveRecord::Rollback
    end
    result
  end

  def lines(reply)
    (reply.respond_to?(:text) ? reply.text : reply.to_s).lines.map(&:strip).sort
  end

  # What every recurring job that looks at chats sends, awards and pays.
  def after_jobs(of)
    already_sent = fake_telegram.sent_messages.size
    perform_enqueued_jobs do
      [ CamertonRemindersJob, CheckAllAchievementsJob, PointsSummariesJob ].each(&:perform_now)
      %w[release week month].each { |kind| CloseAchievementPeriodsJob.perform_now(kind) }
      CheckAchievementsJob.perform_now(Chat.find(of.id))
    end
    {
      "messages sent" => fake_telegram.sent_messages.drop(already_sent).select { |message| message[:chat_id].to_s == of.telegram_id }.pluck(:text).sort,
      "achievements" => of.achievements.reload.map { |achievement| achievement.attributes.except("id", "created_at", "updated_at") }.sort_by(&:to_s),
      # An achievement's key holds its row id, new in every snapshot.
      "points" => of.points.reload.pluck(:user_id, :reward_key, :amount)
        .map { |user_id, key, amount| [ user_id, key&.sub(/\Aachievement-\d+/, "achievement"), amount ] }.sort_by(&:to_s)
    }
  end

  it "changes nothing in the chat but its game" do
    before = snapshot(chat)
    import

    expect(snapshot(chat)).to eq(before)
  end

  it "changes nothing in any other chat of the same people" do
    before = snapshot(other_chat)
    import

    expect(snapshot(other_chat)).to eq(before)
  end

  it "gets no messages, achievements or points of its own" do
    archive = import

    expect(after_jobs(archive).values).to all(be_empty)
  end

  it "leaves a re-shared release new to the chat, without the archive's reviews" do
    import
    release = Release.find_by!(title: "Hidden 0")
    share = create(:release_share, chat: chat, release: release, user: users.first, shared_at: Time.current)

    announcement = Camerton::ShareAnnouncement.new(share).text
    card = Camerton::ReleaseCard.new(share).text

    expect(announcement).to include("Hidden 0")
    expect(announcement).not_to include("вже скидали")
    expect(card).not_to match(%r{10|1/10|космос})
    expect(lines(Camerton::StatsCommand.new(command: "що послухати", chat: chat, user: users.second).call).join).to include("Hidden 0")
  end

  it "would be noticed everywhere above if its rows were the chat's own" do
    before = snapshot(chat)
    archive = import
    ReleaseShare.where(chat: archive).update_all(chat_id: chat.id, announced_at: shared_at)
    Review.where(chat: archive).update_all(chat_id: chat.id)

    after = snapshot(chat)

    expect(before.keys.select { |name| before[name] == after[name] }).to be_empty
  end
end
