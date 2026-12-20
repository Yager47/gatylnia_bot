require "rails_helper"

RSpec.describe Camerton::ToListen do
  let(:chat) { create(:chat, telegram_id: "-1001234567890", camerton_enabled: true) }
  let(:olya) { create(:user, first_name: "Olya", last_name: nil, username: "olya", chats: [ chat ]) }
  let(:sharer) { create(:user, chats: [ chat ]) }

  def shared(title, at:, kind: :resolved, by: sharer, genres: nil, styles: nil, artist: "Artist", **share)
    release = create(:release, kind, status: :resolved, artist: artist, title: title, genres: genres, styles: styles)
    create(:release_share, chat: chat, release: release, user: by, shared_at: at, **share)
    release
  end

  def to_listen(user = olya, **filters)
    described_class.new(chat: chat, user: user, **filters).text
  end

  # The release lines without their links.
  def names(**filters)
    to_listen(**filters).lines.map { |line| line.strip.gsub(/<[^>]+>/, "") }[2..]
  end

  it "lists unscored releases of any age, newest first, each linking to its share" do
    scored = shared("Scored", at: 1.hour.ago)
    create(:review, chat: chat, release: scored, user: olya, score: 6)
    replied = shared("Replied", at: 2.hours.ago)
    create(:review, chat: chat, release: replied, user: olya, score: nil) # not a review
    shared("Album", at: 1.day.ago, kind: :album, telegram_message_id: 42)
    shared("Old", at: 1.year.ago, telegram_message_id: 7)

    expect(to_listen).to eq(<<~TEXT.strip)
      🎧 Що ще послухати — Olya:

      <a href="https://t.me/c/1234567890/#{ReleaseShare.find_by(release: replied).telegram_message_id}">🎵 Artist — Replied</a>
      <a href="https://t.me/c/1234567890/42">💿 Artist — Album</a>
      <a href="https://t.me/c/1234567890/7">🎵 Artist — Old</a>
    TEXT
  end

  it "escapes the member's name" do
    olya.update!(first_name: "<Olya & Co>")

    expect(to_listen).to eq("🎧 &lt;Olya &amp; Co&gt;: усе вже оцінено.")
  end

  it "shows the 10 latest and which page of how many" do
    12.times { |index| shared("R#{index}", at: index.days.ago) }

    expect(names).to eq([ *(0..9).map { |index| "🎵 Artist — R#{index}" }, "", "сторінка 1 з 2 · усього 12" ])
  end

  describe "pages" do
    before { 23.times { |index| shared("R#{index}", at: index.days.ago) } }

    it "shows the next 10 on a later page" do
      list = described_class.new(chat: chat, user: olya, page: 1)

      expect(names(page: 1)).to eq([ *(10..19).map { |index| "🎵 Artist — R#{index}" }, "", "сторінка 2 з 3 · усього 23" ])
      expect(list.pages).to eq(3)
      expect(list.page).to eq(1)
    end

    it "shows the last page for one past it, as the list can shrink between presses" do
      list = described_class.new(chat: chat, user: olya, page: 7)

      expect(list.page).to eq(2)
      expect(names(page: 7)).to eq([ *(20..22).map { |index| "🎵 Artist — R#{index}" }, "", "сторінка 3 з 3 · усього 23" ])
    end

    it "keeps the skips left after the page line on the member's own list" do
      expect(to_listen(show_skips: true, page: 1).lines.last(3).map(&:strip))
        .to eq([ "сторінка 2 з 3 · усього 23", "", "⏭ Пропусків лишилось цього місяця: 5/5" ])
    end
  end

  it "orders a re-shared release by its latest share, once, and links to that share" do
    old = shared("Old", at: 1.year.ago, telegram_message_id: 7)
    shared("Middle", at: 1.month.ago)
    create(:release_share, chat: chat, release: old, user: sharer, shared_at: 1.day.ago, telegram_message_id: 99)

    expect(names).to eq([ "🎵 Artist — Old", "🎵 Artist — Middle" ])
    expect(to_listen).to include(%(<a href="https://t.me/c/1234567890/99">🎵 Artist — Old</a>))
  end

  it "leaves out releases the member shared, even when someone else re-shared them, and other chats" do
    mine = shared("Mine", at: 1.month.ago, by: olya)
    create(:release_share, chat: chat, release: mine, user: sharer, shared_at: 1.day.ago)
    create(:release_share, release: create(:release, :resolved), shared_at: 1.day.ago) # another chat

    expect(to_listen).to eq("🎧 Olya: усе вже оцінено.")
  end

  it "keeps a release the member only re-shared after someone else" do
    release = shared("Theirs", at: 1.month.ago)
    create(:release_share, chat: chat, release: release, user: olya, shared_at: 1.day.ago, telegram_message_id: 77)

    expect(to_listen).to include(%(<a href="https://t.me/c/1234567890/77">🎵 Artist — Theirs</a>))
  end

  it "keeps a release the member re-shared from another member's import" do
    release = shared("Imported", at: 1.day.ago, by: olya, telegram_message_id: 78)
    create(:review, chat: chat, release: release, user: sharer, score: 7, scored_at: 1.month.ago, source: :spreadsheet)

    expect(to_listen).to include(%(<a href="https://t.me/c/1234567890/78">🎵 Artist — Imported</a>))
  end

  describe "skips" do
    it "leaves out releases the member skipped, and not other members' skips" do
      skipped = shared("Skipped", at: 1.hour.ago)
      shared("Kept", at: 2.hours.ago)
      create(:release_skip, chat: chat, user: olya, release: skipped)
      create(:release_skip, chat: chat, user: sharer, release: create(:release, :resolved))

      expect(names).to eq([ "🎵 Artist — Kept" ])
    end

    it "shows the skips left this month only when asked to" do
      shared("A", at: 1.hour.ago)
      create(:release_skip, chat: chat, user: olya)

      expect(to_listen(show_skips: true).lines.last(2).map(&:strip)).to eq([ "", "⏭ Пропусків лишилось цього місяця: 4/5" ])
      expect(to_listen).not_to include("Пропусків")
    end

    it "adds one query for the skips left" do
      shared("A", at: 1.hour.ago)
      imported("B", at: 1.hour.ago)
      olya

      expect(count_queries { to_listen(show_skips: true) }).to eq(8)
    end
  end

  # Scored by `by` from a ratings file: never shared in the chat.
  def imported(title, at:, kind: :resolved, by: sharer, score: 7, genres: nil)
    release = create(:release, kind, status: :resolved, artist: "Artist", title: title, genres: genres)
    create(:review, chat: chat, release: release, user: by, score: score, scored_at: at, source: :spreadsheet)
    release
  end

  describe "imported releases" do
    it "lists releases only another member imported, by when they were last scored, linking to the platform" do
      shared("Shared", at: 2.days.ago, telegram_message_id: 5)
      album = imported("Imported", at: 1.day.ago, kind: :album)
      create(:review, chat: chat, release: album, user: create(:user, chats: [ chat ]), score: 4, scored_at: 3.days.ago)
      imported("Older", at: 1.month.ago)

      expect(to_listen).to eq(<<~TEXT.strip)
        🎧 Що ще послухати — Olya:

        <a href="#{album.url}">💿 Artist — Imported</a>
        <a href="https://t.me/c/1234567890/5">🎵 Artist — Shared</a>
        <a href="#{Release.find_by!(title: "Older").url}">🎵 Artist — Older</a>
      TEXT
    end

    it "leaves out the member's own imports and ones they scored, keeping a shared one linked to its share" do
      imported("Mine", at: 1.day.ago, by: olya)
      scored = imported("Scored", at: 1.day.ago)
      create(:review, chat: chat, release: scored, user: olya, score: 5, scored_at: 1.hour.ago)
      imported("Not a review", at: 1.day.ago, score: nil)
      both = shared("Both", at: 1.month.ago, telegram_message_id: 9)
      create(:review, chat: chat, release: both, user: sharer, score: 8, scored_at: 1.day.ago)
      create(:review, release: create(:release, :resolved), score: 8, scored_at: 1.day.ago) # another chat

      expect(to_listen).to eq(<<~TEXT.strip)
        🎧 Що ще послухати — Olya:

        <a href="https://t.me/c/1234567890/9">🎵 Artist — Both</a>
      TEXT
    end

    it "shows the 10 latest of shares and imports together and counts the rest of both" do
      6.times { |index| shared("S#{index}", at: (2 * index).hours.ago) }
      6.times { |index| imported("I#{index}", at: (2 * index + 1).hours.ago) }

      expect(names).to eq([ *(0..4).flat_map { |index| [ "🎵 Artist — S#{index}", "🎵 Artist — I#{index}" ] }, "", "сторінка 1 з 2 · усього 12" ])
      expect(names(page: 1)).to eq([ "🎵 Artist — S5", "🎵 Artist — I5", "", "сторінка 2 з 2 · усього 12" ])
    end

    it "pages through shares and imports however they mix" do
      3.times { |index| imported("I#{index}", at: index.hours.ago) }
      12.times { |index| shared("S#{index}", at: (index + 3).hours.ago) }

      expect(names(page: 1)).to eq([ *(7..11).map { |index| "🎵 Artist — S#{index}" }, "", "сторінка 2 з 2 · усього 15" ])
    end

    it "filters them by kind and genre, and counts an imported genre as found" do
      imported("Jazz album", at: 1.day.ago, kind: :album, genres: [ "Jazz" ])
      imported("Rock song", at: 1.day.ago, genres: [ "Rock" ])

      expect(names(kind: "album")).to eq([ "💿 Artist — Jazz album" ])
      expect(names(query: "rock")).to eq([ "🎵 Artist — Rock song" ])
      expect(to_listen(kind: "song", query: "jazz")).to eq("🎧 Не знайшов у чаті пісень з жанром чи артистом «jazz».")

      create(:review, chat: chat, release: Release.find_by!(title: "Jazz album"), user: olya, score: 6, scored_at: 1.hour.ago)
      expect(to_listen(query: "jazz")).to eq("🎧 Olya (jazz): усе вже оцінено.")
    end
  end

  describe "filters" do
    before do
      shared("Rock song", at: 1.hour.ago, genres: [ "Rock" ], styles: [ "Post-Punk" ])
      shared("Rock album", at: 2.hours.ago, kind: :album, genres: [ "Rock" ])
      shared("Jazz album", at: 3.hours.ago, kind: :album, genres: [ "Jazz" ])
      shared("Unknown album", at: 4.hours.ago, kind: :album)
    end

    it "lists only albums or songs, naming the filter" do
      expect(to_listen(kind: "album").lines.first.strip).to eq("🎧 Що ще послухати — Olya (альбоми):")
      expect(names(kind: "album")).to eq([ "💿 Artist — Rock album", "💿 Artist — Jazz album", "💿 Artist — Unknown album" ])
      expect(names(kind: "song")).to eq([ "🎵 Artist — Rock song" ])
    end

    it "lists only a genre or style, alone or with a kind" do
      expect(to_listen(query: "rock").lines.first.strip).to eq("🎧 Що ще послухати — Olya (rock):")
      expect(names(query: "rock")).to eq([ "🎵 Artist — Rock song", "💿 Artist — Rock album" ])
      expect(names(query: "post-punk")).to eq([ "🎵 Artist — Rock song" ])
      expect(to_listen(kind: "album", query: "rock").lines.first.strip).to eq("🎧 Що ще послухати — Olya (альбоми, rock):")
      expect(names(kind: "album", query: "rock")).to eq([ "💿 Artist — Rock album" ])
    end

    it "finds the text in the artist too, alongside genres" do
      shared("Giant Steps", at: 5.hours.ago, artist: "John Coltrane")
      shared("Jazz Riffs", at: 6.hours.ago, artist: "Jazzanova", kind: :album)

      expect(to_listen(query: "coltrane").lines.first.strip).to eq("🎧 Що ще послухати — Olya (coltrane):")
      expect(names(query: "coltrane")).to eq([ "🎵 John Coltrane — Giant Steps" ])
      expect(names(query: "jazz")).to eq([ "💿 Artist — Jazz album", "💿 Jazzanova — Jazz Riffs" ])
      expect(names(kind: "album", query: "coltrane")).to be_nil
      expect(to_listen(kind: "album", query: "coltrane")).to eq("🎧 Не знайшов у чаті альбомів з жанром чи артистом «coltrane».")
    end

    it "counts the rest within the filter" do
      11.times { |index| shared("More jazz #{index}", at: 1.day.ago, kind: :album, genres: [ "Jazz" ]) }

      expect(names(query: "jazz").last).to eq("сторінка 1 з 2 · усього 12")
    end

    it "tells all scored apart from text nobody shared, escaping it" do
      create(:review, chat: chat, release: Release.find_by!(title: "Jazz album"), user: olya, score: 7)

      expect(to_listen(query: "jazz")).to eq("🎧 Olya (jazz): усе вже оцінено.")
      expect(to_listen(kind: "song", query: "jazz")).to eq("🎧 Не знайшов у чаті пісень з жанром чи артистом «jazz».")
      expect(to_listen(query: "<b>polka</b>")).to eq("🎧 Не знайшов у чаті релізів з жанром чи артистом «&lt;b&gt;polka&lt;/b&gt;».")
    end
  end

  it "runs the same number of queries however many releases there are" do
    olya
    shared("A", at: 1.day.ago)
    imported("B", at: 1.day.ago)
    queries_for_few = count_queries { to_listen }

    12.times { |index| shared("More #{index}", at: index.hours.ago) }
    12.times { |index| imported("Imported #{index}", at: index.hours.ago) }
    chat.reload # drops the cached pseudonyms (Chat#member_names), as a new update would

    expect(count_queries { to_listen }).to eq(queries_for_few).and eq(7)
    chat.reload
    expect(count_queries { to_listen(kind: "song") }).to eq(7)
  end

  def count_queries(&block)
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
    count
  end
end
